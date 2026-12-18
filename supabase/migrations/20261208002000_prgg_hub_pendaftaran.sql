-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS PRGG: Pendaftaran PRGG lewat Hub Mahasiswa (JEMBATAN) - DRAF superadmin (8 Des 2026)
--
-- Konteks (Calvin, 8 Des 2026, sipintas-prgg-supabase.md par. 12): pendaftaran PRGG sekarang = dosen memberi daftar
-- tema -> mahasiswa mendaftar di Google Form -> Kaprodi memplot. Kaprodi ingin tetap Google Form; Kadep ingin satu
-- sistem. Rencana berlaku TAHUN DEPAN; sekarang DRAF yang hanya terbuka untuk superadmin (+ mahasiswa uji coba yang
-- diberi akses per orang). Jalur Google Form + unggah CSV kelompok tetap berjalan.
--
-- Keputusan Calvin (8 Des 2026):
--   * Dua tahap pendaftaran per periode PRGG (angkatan; kelompok berlaku untuk PRGG I & II):
--       Tahap I  - usulan mandiri: ketua membuat kelompok, mengundang anggota (anggota menerima/menolak), lalu
--                  mengisi tema & calon dosen pembimbing dan mengajukan.
--       Tahap II - tema dari dosen: dosen memasang tema/batasan (1 tema = 1 kelompok, kuota = jumlah mahasiswa);
--                  mahasiswa melakukan bidding PERORANGAN (pilihan berurutan prioritas); admin menempatkan
--                  mahasiswa ke tema sesuai kuota -> menjadi kelompok.
--   * Dosen memasang tema sendiri sejak draf (tab "Tema PRGG" di SIPINTAS, semua dosen).
--   * Admin/Kaprodi (sementara superadmin) menyetujui calon pembimbing atau mengalihkan ke dosen lain (beban
--     bimbingan), meminta revisi, atau menolak. Disetujui -> prgg_kelompok + anggota + pembimbing PRGG I & II.
--   * Ganti anggota: ketua membuka kunci -> anggota mengajukan keluar -> ketua menyetujui (sama dengan KP).
--   * Setelah fix: log bimbingan (diperiksa pembimbing) dan tautan dokumen per mata kuliah (proposal, laporan
--     pendahuluan, laporan antara = PRGG I; laporan akhir, poster, produk = PRGG II) langsung ke prgg_tautan.
--   * Satu kartu portal "Hub Mahasiswa" (sipintas/hub.html) berisi tab KP, PRGG, Skripsi (segera); tiap tab tetap
--     punya aplikasi core sendiri (kpdaftar, prggdaftar) sehingga bisa diresmikan terpisah.
--
-- Pola: pola-jembatan-mydtgd.md (tabel usulan hanya lewat RPC; verifikator = superadmin selama draf).
-- Jalankan SETELAH 20261208001000_kp_hub_pendaftaran.sql dan 20261124000100_prgg_anggota_tautan.sql.
-- Aman dijalankan ulang. File ASCII murni.
-- =====================================================================

-- ---------------------------------------------------------------- 1. aplikasi jembatan
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('prggdaftar', 'Pendaftaran PRGG', './sipintas/hub.html#/prgg', '{}')
on conflict (id) do update set nama = excluded.nama, url = excluded.url;
-- Pendaftaran KP kini satu halaman dengan PRGG (Hub Mahasiswa); kp.html mengalihkan ke sini
update core.aplikasi set url = './sipintas/hub.html#/kp' where id = 'kpdaftar';

-- ---------------------------------------------------------------- 2. tabel
-- Pengaturan pendaftaran per periode PRGG (dibuka/ditutup admin)
create table if not exists sipintas.prgg_daftar_atur (
  periode_id    uuid primary key references sipintas.prgg_periode(id) on delete cascade,
  tahap1_buka   boolean not null default false,          -- usulan mandiri (Tahap I)
  tema_buka     boolean not null default false,          -- dosen memasang / mengubah tema
  tahap2_buka   boolean not null default false,          -- bidding tema dosen (Tahap II)
  batas_tahap1  date,
  batas_tahap2  date,
  anggota_min   smallint not null default 3 check (anggota_min between 1 and 10),
  anggota_maks  smallint not null default 5 check (anggota_maks between 1 and 10),
  bid_maks      smallint not null default 3 check (bid_maks between 1 and 5),
  catatan       text check (char_length(catatan) <= 1000),
  updated_at    timestamptz not null default now(),
  check (anggota_maks >= anggota_min)
);

create table if not exists sipintas.prgg_tema (
  id          uuid primary key default gen_random_uuid(),
  periode_id  uuid not null references sipintas.prgg_periode(id) on delete cascade,
  dosen_id    uuid not null references core.orang(id),              -- pengusul = calon pembimbing
  judul       text not null check (char_length(btrim(judul)) between 3 and 300),
  deskripsi   text check (char_length(deskripsi) <= 3000),           -- batasan / ruang lingkup
  kbk         text check (char_length(kbk) <= 100),
  kuota       smallint not null default 5 check (kuota between 1 and 10),   -- jumlah mahasiswa (1 tema = 1 kelompok)
  aktif       boolean not null default true,
  dibuat_oleh uuid references core.orang(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists prgg_tema_periode_idx on sipintas.prgg_tema (periode_id, dosen_id);

create table if not exists sipintas.prgg_daftar (
  id                  uuid primary key default gen_random_uuid(),
  periode_id          uuid not null references sipintas.prgg_periode(id) on delete cascade,
  sumber              text not null default 'mandiri' check (sumber in ('mandiri','tema')),
  tema_id             uuid references sipintas.prgg_tema(id) on delete set null,
  ketua_id            uuid not null references core.orang(id),
  status              text not null default 'draf' check (status in ('draf','diajukan','revisi','disetujui','ditolak')),
  judul               text check (char_length(judul) <= 500),
  deskripsi           text check (char_length(deskripsi) <= 3000),
  calon_pembimbing_id uuid references core.orang(id),
  pembimbing_id       uuid references core.orang(id),
  kunci_anggota       boolean not null default true,
  catatan_admin       text check (char_length(catatan_admin) <= 1000),
  kelompok_id         uuid references sipintas.prgg_kelompok(id) on delete set null,
  diajukan_at         timestamptz,
  diputus_oleh        uuid references core.orang(id) on delete set null,
  diputus_at          timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index if not exists prgg_daftar_periode_idx on sipintas.prgg_daftar (periode_id, status);
create index if not exists prgg_daftar_kelompok_idx on sipintas.prgg_daftar (kelompok_id);
create index if not exists prgg_daftar_tema_idx on sipintas.prgg_daftar (tema_id);

create table if not exists sipintas.prgg_daftar_anggota (
  id           uuid primary key default gen_random_uuid(),
  daftar_id    uuid not null references sipintas.prgg_daftar(id) on delete cascade,
  mahasiswa_id uuid not null references core.orang(id),
  status       text not null default 'diundang' check (status in ('diundang','diterima','ditolak','minta_keluar')),
  urutan       smallint not null default 1,
  diundang_at  timestamptz not null default now(),
  direspons_at timestamptz,
  unique (daftar_id, mahasiswa_id)
);
create index if not exists prgg_daftar_anggota_mhs_idx on sipintas.prgg_daftar_anggota (mahasiswa_id, status);

create table if not exists sipintas.prgg_bid (
  id           uuid primary key default gen_random_uuid(),
  periode_id   uuid not null references sipintas.prgg_periode(id) on delete cascade,
  tema_id      uuid not null references sipintas.prgg_tema(id) on delete cascade,
  mahasiswa_id uuid not null references core.orang(id),
  prioritas    smallint not null check (prioritas between 1 and 5),
  alasan       text check (char_length(alasan) <= 500),
  status       text not null default 'menunggu' check (status in ('menunggu','diterima','tidak')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (tema_id, mahasiswa_id)
);
create index if not exists prgg_bid_mhs_idx on sipintas.prgg_bid (periode_id, mahasiswa_id);
create index if not exists prgg_bid_tema_idx on sipintas.prgg_bid (tema_id);

create table if not exists sipintas.prgg_bimbingan (
  id             uuid primary key default gen_random_uuid(),
  daftar_id      uuid not null references sipintas.prgg_daftar(id) on delete cascade,
  mahasiswa_id   uuid not null references core.orang(id),            -- pencatat
  mk_id          integer references sipintas.prgg_mk(id) on delete set null,
  tanggal        date not null,
  topik          text not null check (btrim(topik) <> '' and char_length(topik) <= 4000),
  link           text check (link ~* '^https?://' and char_length(link) <= 1000),
  diperiksa_oleh uuid references core.orang(id) on delete set null,
  diperiksa_at   timestamptz,
  catatan_dosen  text check (char_length(catatan_dosen) <= 2000),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index if not exists prgg_bimbingan_daftar_idx on sipintas.prgg_bimbingan (daftar_id, tanggal);

do $$
declare t text;
begin
  foreach t in array array['prgg_daftar_atur','prgg_tema','prgg_daftar','prgg_bid','prgg_bimbingan'] loop
    execute format('drop trigger if exists trg_upd on sipintas.%I', t);
    execute format('create trigger trg_upd before update on sipintas.%I for each row execute function private.set_updated_at()', t);
  end loop;
  foreach t in array array['prgg_tema','prgg_daftar','prgg_daftar_anggota','prgg_bid','prgg_bimbingan'] loop
    execute format('drop trigger if exists trg_audit on sipintas.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sipintas.%I for each row execute function private.catat_audit(''id'')', t);
  end loop;
  foreach t in array array['prgg_daftar_atur','prgg_tema','prgg_daftar','prgg_daftar_anggota','prgg_bid','prgg_bimbingan'] loop
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);   -- hanya lewat RPC
  end loop;
end $$;
drop trigger if exists trg_audit on sipintas.prgg_daftar_atur;
create trigger trg_audit after insert or update or delete on sipintas.prgg_daftar_atur
  for each row execute function private.catat_audit('periode_id');

-- ---------------------------------------------------------------- 3. akses & helper
create or replace function private.prgg_hub_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.orang_saya() is not null and private.level_akses('prggdaftar') is not null
$$;
-- Verifikator pendaftaran PRGG: sementara superadmin saja (draf). Nanti: or private.prgg_admin() / Kaprodi.
create or replace function private.prgg_daftar_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.is_superadmin(), false)
$$;
-- Periode yang sedang dipakai pendaftaran: terbaru yang punya pengaturan & tahap terbuka; bila tidak ada, terbaru
-- yang punya pengaturan (agar hasil/kelompok tetap terlihat)
create or replace function private.prgg_periode_daftar()
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select p.id from sipintas.prgg_periode p join sipintas.prgg_daftar_atur a on a.periode_id = p.id
      where not p.dikunci and (a.tahap1_buka or a.tema_buka or a.tahap2_buka) order by p.kode desc limit 1),
    (select p.id from sipintas.prgg_periode p join sipintas.prgg_daftar_atur a on a.periode_id = p.id
      where not p.dikunci order by p.kode desc limit 1))
$$;
-- Pengajuan aktif mahasiswa di suatu periode (anggota yang sudah bergabung; belum ditolak)
create or replace function private.prgg_daftar_aktif(p_mhs uuid, p_periode uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select a.daftar_id from sipintas.prgg_daftar_anggota a join sipintas.prgg_daftar d on d.id = a.daftar_id
   where a.mahasiswa_id = p_mhs and d.periode_id = p_periode and a.status in ('diterima','minta_keluar') and d.status <> 'ditolak'
   limit 1
$$;
-- Sudah tercatat di kelompok penilaian periode itu dari jalur lain (unggah CSV / admin)?
create or replace function private.prgg_sudah_berkelompok(p_mhs uuid, p_periode uuid, p_kecuali uuid default null)
returns integer language sql stable security definer set search_path = '' as $$
  select k.no from sipintas.prgg_anggota g join sipintas.prgg_kelompok k on k.id = g.kelompok_id
   where g.periode_id = p_periode and g.mahasiswa_id = p_mhs and g.kelompok_id is distinct from p_kecuali limit 1
$$;
create or replace function private.prgg_daftar_ketua(p_daftar uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.prgg_daftar d where d.id = p_daftar and d.ketua_id = private.orang_saya())
$$;
-- Pembimbing (PRGG I atau II) kelompok penilaian hasil pengajuan ini?
create or replace function private.prgg_daftar_pembimbing(p_daftar uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.prgg_daftar d join sipintas.prgg_penilaian p on p.kelompok_id = d.kelompok_id
                   join sipintas.prgg_komponen k on k.id = p.komponen_id
                  where d.id = p_daftar and k.kode = 'pembimbing' and p.penilai_id = private.orang_saya())
$$;
create or replace function private.prgg_daftar_lihat(p_daftar uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.prgg_daftar_admin() or private.prgg_admin() or private.prgg_pantau()
      or exists (select 1 from sipintas.prgg_daftar_anggota a where a.daftar_id = p_daftar and a.mahasiswa_id = private.orang_saya())
      or private.prgg_daftar_pembimbing(p_daftar)
$$;
create or replace function private.prgg_bernilai(p_kelompok uuid, p_mhs uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                  where p.kelompok_id = p_kelompok and n.mahasiswa_id = p_mhs)
$$;
revoke all on function private.prgg_hub_boleh(), private.prgg_daftar_admin(), private.prgg_periode_daftar(),
  private.prgg_daftar_aktif(uuid, uuid), private.prgg_sudah_berkelompok(uuid, uuid, uuid), private.prgg_daftar_ketua(uuid),
  private.prgg_daftar_pembimbing(uuid), private.prgg_daftar_lihat(uuid), private.prgg_bernilai(uuid, uuid) from public, anon;
grant execute on function private.prgg_hub_boleh(), private.prgg_daftar_admin() to authenticated;

-- Teks & tautan (sama dengan KP)
create or replace function private.prgg_teks(p jsonb, k text, maks int)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(regexp_replace(coalesce(p ->> k, ''), '[ \t]+', ' ', 'g')), '');
begin
  if char_length(v) > maks then raise exception 'Isian % maksimal % karakter.', replace(k, '_', ' '), maks using errcode = '22023'; end if;
  return v;
end $$;
create or replace function private.prgg_url(p jsonb, k text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> k, '')), '');
begin
  if v is not null and v !~* '^https?://\S+$' then
    raise exception 'Tautan % harus diawali http:// atau https:// (mis. tautan Google Drive).', replace(replace(k, 'link_', ''), '_', ' ') using errcode = '22023';
  end if;
  if char_length(v) > 1000 then raise exception 'Tautan terlalu panjang.' using errcode = '22023'; end if;
  return v;
end $$;
revoke all on function private.prgg_teks(jsonb, text, int), private.prgg_url(jsonb, text) from public, anon, authenticated;

-- Ringkas info periode pendaftaran (jsonb)
create or replace function private.prgg_atur_json(p_periode uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'kode', p.kode, 'nama', p.nama, 'dikunci', p.dikunci,
    'tahap1_buka', coalesce(a.tahap1_buka, false), 'tema_buka', coalesce(a.tema_buka, false), 'tahap2_buka', coalesce(a.tahap2_buka, false),
    'batas_tahap1', a.batas_tahap1, 'batas_tahap2', a.batas_tahap2, 'anggota_min', coalesce(a.anggota_min, 3),
    'anggota_maks', coalesce(a.anggota_maks, 5), 'bid_maks', coalesce(a.bid_maks, 3), 'catatan', a.catatan, 'diatur', a.periode_id is not null,
    'mk', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'kode', m.kode, 'nama', m.nama, 'urutan', m.urutan, 'semester_ke', m.semester_ke)
                    order by m.urutan) from sipintas.prgg_mk m where m.periode_id = p.id), '[]'))
  from sipintas.prgg_periode p left join sipintas.prgg_daftar_atur a on a.periode_id = p.id
  where p.id = p_periode
$$;
revoke all on function private.prgg_atur_json(uuid) from public, anon, authenticated;

create or replace function private.prgg_dosen_json(p_orang uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when p_orang is null then null else
    (select jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama))
       from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = p_orang) end
$$;
revoke all on function private.prgg_dosen_json(uuid) from public, anon, authenticated;

-- Rincian satu pengajuan (jsonb): hub, antrean admin
create or replace function private.prgg_daftar_json(p_daftar uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select to_jsonb(d) - 'calon_pembimbing_id' - 'pembimbing_id' - 'diputus_oleh' || jsonb_build_object(
    'calon_pembimbing', private.prgg_dosen_json(d.calon_pembimbing_id),
    'pembimbing', coalesce(
       (select jsonb_agg(jsonb_build_object('mk', m.nama, 'mk_id', m.id, 'id', p.penilai_id, 'kode', dd.kode_dosen,
                                            'nama', coalesce(dd.nama_gelar, o.nama)) order by m.urutan)
          from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id and k.kode = 'pembimbing'
          join sipintas.prgg_mk m on m.id = k.mk_id join core.orang o on o.id = p.penilai_id
          left join core.dosen dd on dd.orang_id = p.penilai_id
         where p.kelompok_id = d.kelompok_id),
       case when d.pembimbing_id is not null then jsonb_build_array(private.prgg_dosen_json(d.pembimbing_id)) end),
    'ketua', jsonb_build_object('id', d.ketua_id, 'nama', ko.nama, 'nim', km.nim),
    'tema', case when d.tema_id is not null then (select jsonb_build_object('id', t.id, 'judul', t.judul, 'dosen', private.prgg_dosen_json(t.dosen_id))
                                                     from sipintas.prgg_tema t where t.id = d.tema_id) end,
    'periode', private.prgg_atur_json(d.periode_id),
    'kelompok_no', k.no, 'kelompok_judul', k.judul,
    'tautan', coalesce((select jsonb_agg(to_jsonb(t) - 'kelompok_id' - 'periode_id' - 'updated_at' order by t.mk_id)
                          from sipintas.prgg_tautan t where t.kelompok_id = d.kelompok_id), '[]'),
    'anggota', coalesce((select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'email', o.email,
                  'status', a.status, 'ketua', a.mahasiswa_id = d.ketua_id, 'diundang_at', a.diundang_at, 'direspons_at', a.direspons_at)
                  order by (a.mahasiswa_id = d.ketua_id) desc, a.urutan, a.diundang_at)
               from sipintas.prgg_daftar_anggota a join core.orang o on o.id = a.mahasiswa_id
               left join core.mahasiswa m on m.orang_id = a.mahasiswa_id where a.daftar_id = d.id), '[]'),
    'jumlah_bimbingan', (select count(*) from sipintas.prgg_bimbingan b where b.daftar_id = d.id),
    'bimbingan_belum_diperiksa', (select count(*) from sipintas.prgg_bimbingan b where b.daftar_id = d.id and b.diperiksa_at is null))
  from sipintas.prgg_daftar d
  join core.orang ko on ko.id = d.ketua_id
  left join core.mahasiswa km on km.orang_id = d.ketua_id
  left join sipintas.prgg_kelompok k on k.id = d.kelompok_id
  where d.id = p_daftar
$$;
revoke all on function private.prgg_daftar_json(uuid) from public, anon, authenticated;

-- Sinkron anggota pengajuan -> prgg_anggota (setelah disetujui)
create or replace function private.prgg_daftar_sinkron(p_daftar uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; a record; v_urut int := 0; warn jsonb := '[]'; v_no int;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if d.kelompok_id is null then return warn; end if;
  for a in select x.mahasiswa_id from sipintas.prgg_daftar_anggota x
            where x.daftar_id = p_daftar and x.status in ('diterima','minta_keluar')
            order by (x.mahasiswa_id = d.ketua_id) desc, x.urutan, x.diundang_at loop
    v_urut := v_urut + 1;
    if exists (select 1 from sipintas.prgg_anggota g where g.kelompok_id = d.kelompok_id and g.mahasiswa_id = a.mahasiswa_id) then
      update sipintas.prgg_anggota set status = 'aktif', urutan = v_urut
       where kelompok_id = d.kelompok_id and mahasiswa_id = a.mahasiswa_id and (status <> 'aktif' or urutan is distinct from v_urut);
    else
      v_no := private.prgg_sudah_berkelompok(a.mahasiswa_id, d.periode_id, d.kelompok_id);
      if v_no is not null then
        raise exception 'Mahasiswa % sudah terdaftar di kelompok PRGG % periode ini (mis. dari unggah CSV). Keluarkan dulu dari kelompok itu di Admin PRGG.',
          (select nim from core.mahasiswa where orang_id = a.mahasiswa_id), v_no using errcode = '23505';
      end if;
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (d.kelompok_id, a.mahasiswa_id, d.periode_id, v_urut);
    end if;
  end loop;
  for a in select g.mahasiswa_id from sipintas.prgg_anggota g where g.kelompok_id = d.kelompok_id
            and not exists (select 1 from sipintas.prgg_daftar_anggota x where x.daftar_id = p_daftar and x.mahasiswa_id = g.mahasiswa_id
                            and x.status in ('diterima','minta_keluar')) loop
    if private.prgg_bernilai(d.kelompok_id, a.mahasiswa_id) then
      update sipintas.prgg_anggota set status = 'mundur' where kelompok_id = d.kelompok_id and mahasiswa_id = a.mahasiswa_id;
      warn := warn || jsonb_build_object('pesan', 'Anggota yang sudah bernilai ditandai mundur di penilaian.');
    else
      delete from sipintas.prgg_anggota where kelompok_id = d.kelompok_id and mahasiswa_id = a.mahasiswa_id;
    end if;
  end loop;
  return warn;
end $$;
revoke all on function private.prgg_daftar_sinkron(uuid) from public, anon, authenticated;

-- Buat kelompok penilaian dari pengajuan yang disetujui: nomor berikutnya, judul, anggota, pembimbing PRGG I & II
create or replace function private.prgg_daftar_jadikan_kelompok(p_daftar uuid, p_pembimbing uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d record; v_no int; v_kel uuid; k record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if private.prgg_periode_terkunci(d.periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  select coalesce(max(no), 0) + 1 into v_no from sipintas.prgg_kelompok where periode_id = d.periode_id;
  insert into sipintas.prgg_kelompok (periode_id, no, judul, catatan)
  values (d.periode_id, v_no, d.judul, case d.sumber when 'tema' then 'Dari Pendaftaran PRGG (tema dosen)' else 'Dari Pendaftaran PRGG (usulan mahasiswa)' end)
  returning id into v_kel;
  update sipintas.prgg_daftar set kelompok_id = v_kel where id = p_daftar;
  for k in select c.id from sipintas.prgg_komponen c join sipintas.prgg_mk m on m.id = c.mk_id
            where m.periode_id = d.periode_id and c.kode = 'pembimbing' loop
    insert into sipintas.prgg_penilaian (kelompok_id, komponen_id, penilai_id)      -- asal kelompok tercatat di prgg_kelompok.catatan
    values (v_kel, k.id, p_pembimbing);
  end loop;
  perform private.prgg_daftar_sinkron(p_daftar);
  return v_kel;
end $$;
revoke all on function private.prgg_daftar_jadikan_kelompok(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. profil Hub Mahasiswa (satu halaman KP + PRGG)
create or replace function sipintas.hub_mhs_saya()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.orang_saya() is null then null else jsonb_build_object(
    'nama', o.nama, 'email', o.email, 'nim', m.nim, 'mahasiswa', m.nim is not null,
    'superadmin', coalesce(private.is_superadmin(), false),
    'sipintas', private.level_akses('sipintas') is not null or private.kp_admin() or private.prgg_admin(),
    'kp', private.level_akses('kpdaftar') is not null,
    'prgg', private.level_akses('prggdaftar') is not null,
    'kp_admin', private.kp_daftar_admin(), 'prgg_admin', private.prgg_daftar_admin()) end
  from core.orang o left join core.mahasiswa m on m.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- ---------------------------------------------------------------- 5. RPC mahasiswa (hub)
create or replace function sipintas.prgg_hub_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_per uuid; v_aktif uuid; v_mhs record; v_no int; v_alasan text;
begin
  if not private.prgg_hub_boleh() then return null; end if;
  select m.nim, o.nama, o.email into v_mhs from core.orang o left join core.mahasiswa m on m.orang_id = o.id where o.id = v_me;
  v_per := private.prgg_periode_daftar();
  if v_per is not null then
    v_aktif := coalesce(private.prgg_daftar_aktif(v_me, v_per),
      (select d.id from sipintas.prgg_daftar d where d.ketua_id = v_me and d.periode_id = v_per and d.status <> 'ditolak' limit 1));
    v_no := private.prgg_sudah_berkelompok(v_me, v_per, (select kelompok_id from sipintas.prgg_daftar where id = v_aktif));
    v_alasan := case
      when v_mhs.nim is null then 'Hanya mahasiswa yang dapat memilih tema.'
      when v_no is not null then format('Anda sudah tercatat di kelompok PRGG %s periode ini.', v_no)
      when v_aktif is not null then 'Anda sudah tergabung dalam pengajuan kelompok (Tahap I). Untuk ikut bidding, keluar atau hapus pengajuan itu dulu.'
      when exists (select 1 from sipintas.prgg_bid b where b.periode_id = v_per and b.mahasiswa_id = v_me and b.status = 'diterima') then 'Anda sudah ditempatkan pada tema dosen.'
      when not coalesce((select tahap2_buka from sipintas.prgg_daftar_atur where periode_id = v_per), false) then 'Bidding tema dosen (Tahap II) belum/tidak dibuka.'
    end;
  end if;
  return jsonb_build_object(
    'nama', v_mhs.nama, 'email', v_mhs.email, 'nim', v_mhs.nim, 'mahasiswa', v_mhs.nim is not null,
    'verifikator', private.prgg_daftar_admin(),
    'periode', case when v_per is not null then private.prgg_atur_json(v_per) end,
    'kelompok_lain', v_no,
    'aktif', case when v_aktif is not null then private.prgg_daftar_json(v_aktif) end,
    'undangan', coalesce((select jsonb_agg(private.prgg_daftar_json(a.daftar_id) order by a.diundang_at)
                          from sipintas.prgg_daftar_anggota a join sipintas.prgg_daftar d on d.id = a.daftar_id
                          where a.mahasiswa_id = v_me and a.status = 'diundang' and d.status <> 'ditolak' and d.periode_id = v_per), '[]'),
    'bid', coalesce((select jsonb_agg(jsonb_build_object('tema_id', b.tema_id, 'judul', t.judul, 'dosen', private.prgg_dosen_json(t.dosen_id),
                       'prioritas', b.prioritas, 'alasan', b.alasan, 'status', b.status) order by b.prioritas)
                     from sipintas.prgg_bid b join sipintas.prgg_tema t on t.id = b.tema_id
                     where b.periode_id = v_per and b.mahasiswa_id = v_me), '[]'),
    'boleh_bid', v_per is not null and v_alasan is null,
    'alasan_bid', v_alasan,
    'riwayat', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'status', d.status, 'judul', d.judul, 'periode', p.nama,
                          'catatan_admin', d.catatan_admin, 'updated_at', d.updated_at) order by d.updated_at desc)
                         from sipintas.prgg_daftar d join sipintas.prgg_periode p on p.id = d.periode_id
                         where d.id is distinct from v_aktif and (d.status = 'ditolak' or d.periode_id is distinct from v_per)
                           and exists (select 1 from sipintas.prgg_daftar_anggota a where a.daftar_id = d.id and a.mahasiswa_id = v_me)), '[]'));
end $$;

create or replace function sipintas.prgg_hub_dosen()
returns table (orang_id uuid, kode text, nama text) language sql stable security definer set search_path = '' as $$
  select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama)
    from core.dosen d join core.orang o on o.id = d.orang_id
   where (private.prgg_hub_boleh() or private.prgg_daftar_admin()) and d.status in ('Aktif','') and o.aktif
   order by coalesce(d.nama_gelar, o.nama)
$$;

-- Daftar tema dosen yang dibuka untuk bidding (periode pendaftaran)
create or replace function sipintas.prgg_hub_tema()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_per uuid := private.prgg_periode_daftar(); v_me uuid := private.orang_saya();
begin
  if not private.prgg_hub_boleh() or v_per is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'judul', t.judul, 'deskripsi', t.deskripsi, 'kbk', t.kbk,
            'kuota', t.kuota, 'dosen', private.prgg_dosen_json(t.dosen_id),
            'peminat', (select count(*) from sipintas.prgg_bid b where b.tema_id = t.id and b.status <> 'tidak'),
            'terisi', exists (select 1 from sipintas.prgg_daftar d where d.tema_id = t.id and d.status = 'disetujui'),
            'pilihan_saya', (select b.prioritas from sipintas.prgg_bid b where b.tema_id = t.id and b.mahasiswa_id = v_me))
            order by coalesce((select coalesce(dd.nama_gelar, o.nama) from core.orang o left join core.dosen dd on dd.orang_id = o.id where o.id = t.dosen_id), ''), t.judul)
          from sipintas.prgg_tema t where t.periode_id = v_per and t.aktif), '[]');
end $$;

-- Ketua membuat pengajuan (Tahap I)
create or replace function sipintas.prgg_daftar_buat()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_per uuid := private.prgg_periode_daftar(); v_id uuid; v_no int;
begin
  if not private.prgg_hub_boleh() then raise exception 'Belum memiliki akses Pendaftaran PRGG.' using errcode = '42501'; end if;
  if not exists (select 1 from core.mahasiswa where orang_id = v_me) then
    raise exception 'Hanya mahasiswa yang dapat membuat pengajuan PRGG.' using errcode = '42501';
  end if;
  if v_per is null or not coalesce((select tahap1_buka from sipintas.prgg_daftar_atur where periode_id = v_per), false) then
    raise exception 'Pengajuan kelompok mandiri (Tahap I) sedang tidak dibuka.' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtext('prggdaftar' || v_me::text));
  if private.prgg_daftar_aktif(v_me, v_per) is not null then
    raise exception 'Anda sudah tergabung dalam pengajuan PRGG periode ini.' using errcode = '23505';
  end if;
  v_no := private.prgg_sudah_berkelompok(v_me, v_per);
  if v_no is not null then raise exception 'Anda sudah tercatat di kelompok PRGG % periode ini.', v_no using errcode = '23505'; end if;
  if exists (select 1 from sipintas.prgg_bid where periode_id = v_per and mahasiswa_id = v_me and status <> 'tidak') then
    raise exception 'Anda sedang mengikuti bidding tema dosen. Tarik pilihan tema dulu bila ingin membuat kelompok sendiri.' using errcode = '23505';
  end if;
  insert into sipintas.prgg_daftar (periode_id, ketua_id) values (v_per, v_me) returning id into v_id;
  insert into sipintas.prgg_daftar_anggota (daftar_id, mahasiswa_id, status, urutan, direspons_at) values (v_id, v_me, 'diterima', 1, now());
  update sipintas.prgg_daftar_anggota x set status = 'ditolak', direspons_at = now()
    from sipintas.prgg_daftar d where d.id = x.daftar_id and d.periode_id = v_per
     and x.mahasiswa_id = v_me and x.status = 'diundang' and x.daftar_id <> v_id;
  return private.prgg_daftar_json(v_id);
end $$;

-- Ketua mengundang anggota lewat NIM (maks. anggota_maks termasuk ketua)
create or replace function sipintas.prgg_daftar_undang(p_daftar uuid, p_nim text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_nim text := upper(regexp_replace(coalesce(p_nim, ''), '\s', '', 'g')); v_mhs uuid; v_n int; v_ada record;
        v_maks int; v_no int;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengundang anggota.' using errcode = '42501'; end if;
  if d.status = 'ditolak' then raise exception 'Pengajuan sudah ditolak.' using errcode = '55000'; end if;
  if d.status = 'disetujui' and d.kunci_anggota then
    raise exception 'Kelompok sudah disetujui: buka kunci anggota dulu untuk menambah anggota.' using errcode = '55000';
  end if;
  if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then raise exception 'NIM "%" tidak sesuai format 22/498460/TK/54677.', p_nim using errcode = '22023'; end if;
  select m.orang_id into v_mhs from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.nim = v_nim and o.aktif;
  if v_mhs is null then raise exception 'NIM % belum terdaftar di MyDTGD. Pastikan NIM benar atau hubungi admin departemen.', v_nim using errcode = 'P0002'; end if;
  select * into v_ada from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_mhs;
  if found and v_ada.status <> 'ditolak' then raise exception '% sudah ada di daftar anggota.', v_nim using errcode = '23505'; end if;
  v_maks := coalesce((select anggota_maks from sipintas.prgg_daftar_atur where periode_id = d.periode_id), 5);
  select count(*) into v_n from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status in ('diundang','diterima','minta_keluar');
  if v_n >= v_maks then raise exception 'Maksimal % anggota per kelompok (termasuk ketua).', v_maks using errcode = '22023'; end if;
  if private.prgg_daftar_aktif(v_mhs, d.periode_id) is not null then
    raise exception '% sudah tergabung dalam kelompok PRGG lain.', v_nim using errcode = '23505';
  end if;
  v_no := private.prgg_sudah_berkelompok(v_mhs, d.periode_id, d.kelompok_id);
  if v_no is not null then raise exception '% sudah tercatat di kelompok PRGG % periode ini.', v_nim, v_no using errcode = '23505'; end if;
  if v_ada.id is not null then
    update sipintas.prgg_daftar_anggota set status = 'diundang', diundang_at = now(), direspons_at = null where id = v_ada.id;
  else
    insert into sipintas.prgg_daftar_anggota (daftar_id, mahasiswa_id, urutan)
    values (p_daftar, v_mhs, (select coalesce(max(urutan), 0) + 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar));
  end if;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_batal_undang(p_daftar uuid, p_mahasiswa uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.prgg_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  delete from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status in ('diundang','ditolak');
  if not found then raise exception 'Hanya undangan yang belum diterima yang dapat dibatalkan. Anggota yang sudah bergabung keluar lewat pengajuan keluar.' using errcode = '22023'; end if;
  return private.prgg_daftar_json(p_daftar);
end $$;

-- Anggota yang diundang menerima / menolak
create or replace function sipintas.prgg_daftar_respons(p_daftar uuid, p_terima boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record; v_no int;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status = 'diundang') then
    raise exception 'Undangan tidak ditemukan atau sudah direspons.' using errcode = 'P0002';
  end if;
  if not p_terima then
    update sipintas.prgg_daftar_anggota set status = 'ditolak', direspons_at = now() where daftar_id = p_daftar and mahasiswa_id = v_me;
    return null;
  end if;
  if d.status = 'ditolak' then raise exception 'Pengajuan ini sudah ditolak.' using errcode = '55000'; end if;
  perform pg_advisory_xact_lock(hashtext('prggdaftar' || v_me::text));
  if private.prgg_daftar_aktif(v_me, d.periode_id) is not null then
    raise exception 'Anda sudah tergabung dalam kelompok PRGG lain. Keluar dari kelompok itu dulu.' using errcode = '23505';
  end if;
  v_no := private.prgg_sudah_berkelompok(v_me, d.periode_id, d.kelompok_id);
  if v_no is not null then raise exception 'Anda sudah tercatat di kelompok PRGG % periode ini.', v_no using errcode = '23505'; end if;
  if exists (select 1 from sipintas.prgg_bid where periode_id = d.periode_id and mahasiswa_id = v_me and status <> 'tidak') then
    raise exception 'Anda sedang mengikuti bidding tema dosen. Tarik pilihan tema dulu sebelum bergabung ke kelompok.' using errcode = '23505';
  end if;
  update sipintas.prgg_daftar_anggota set status = 'diterima', direspons_at = now() where daftar_id = p_daftar and mahasiswa_id = v_me;
  update sipintas.prgg_daftar_anggota x set status = 'ditolak', direspons_at = now()
    from sipintas.prgg_daftar y where y.id = x.daftar_id and y.periode_id = d.periode_id
     and x.mahasiswa_id = v_me and x.status = 'diundang' and x.daftar_id <> p_daftar;
  if d.kelompok_id is not null then perform private.prgg_daftar_sinkron(p_daftar); end if;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_kunci(p_daftar uuid, p_kunci boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.prgg_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if exists (select 1 from sipintas.prgg_daftar where id = p_daftar and status = 'ditolak') then
    raise exception 'Pengajuan sudah ditolak.' using errcode = '55000';
  end if;
  update sipintas.prgg_daftar set kunci_anggota = p_kunci where id = p_daftar;
  if p_kunci then
    update sipintas.prgg_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and status = 'minta_keluar';
  end if;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_minta_keluar(p_daftar uuid, p_minta boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Anda bukan anggota kelompok ini.' using errcode = '42501';
  end if;
  if d.ketua_id = v_me then raise exception 'Ketua tidak dapat keluar. Serahkan peran ketua ke anggota lain dulu.' using errcode = '22023'; end if;
  if d.status = 'ditolak' then raise exception 'Pengajuan sudah ditolak.' using errcode = '55000'; end if;
  if p_minta and d.kunci_anggota then raise exception 'Daftar anggota masih dikunci ketua. Minta ketua membuka kunci dulu.' using errcode = '55000'; end if;
  update sipintas.prgg_daftar_anggota set status = case when p_minta then 'minta_keluar' else 'diterima' end
   where daftar_id = p_daftar and mahasiswa_id = v_me;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_putus_keluar(p_daftar uuid, p_mahasiswa uuid, p_setuju boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'minta_keluar') then
    raise exception 'Tidak ada pengajuan keluar dari mahasiswa ini.' using errcode = 'P0002';
  end if;
  if p_setuju then
    if d.kelompok_id is not null and private.prgg_bernilai(d.kelompok_id, p_mahasiswa) then
      raise exception 'Mahasiswa ini sudah punya nilai PRGG; hubungi admin PRGG.' using errcode = '23503';
    end if;
    delete from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
    if d.kelompok_id is not null then perform private.prgg_daftar_sinkron(p_daftar); end if;
  else
    update sipintas.prgg_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
  end if;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_serah_ketua(p_daftar uuid, p_mahasiswa uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  if not private.prgg_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'diterima') then
    raise exception 'Peran ketua hanya dapat diserahkan ke anggota yang sudah bergabung.' using errcode = '22023';
  end if;
  update sipintas.prgg_daftar set ketua_id = p_mahasiswa where id = p_daftar;
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if d.kelompok_id is not null then perform private.prgg_daftar_sinkron(p_daftar); end if;   -- urutan: ketua pertama
  return private.prgg_daftar_json(p_daftar);
end $$;

-- Ketua menyimpan tema (judul), deskripsi singkat, calon pembimbing (sebelum disetujui; usulan mandiri)
create or replace function sipintas.prgg_daftar_simpan(p_daftar uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_k text; v_calon uuid;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengubah pengajuan.' using errcode = '42501'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if d.status not in ('draf','diajukan','revisi') then
    raise exception 'Pengajuan sudah diputus. Judul kelompok selanjutnya diubah oleh dosen pembimbing/admin PRGG.' using errcode = '55000';
  end if;
  if d.sumber = 'tema' then raise exception 'Kelompok dari tema dosen tidak mengubah tema di sini.' using errcode = '55000'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('judul','deskripsi','calon_pembimbing_id') then raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023'; end if;
  end loop;
  begin
    v_calon := case when p_data ? 'calon_pembimbing_id' then nullif(p_data ->> 'calon_pembimbing_id', '')::uuid else d.calon_pembimbing_id end;
  exception when others then raise exception 'Calon pembimbing tidak valid.' using errcode = '22023';
  end;
  if v_calon is not null and v_calon is distinct from d.calon_pembimbing_id
     and not exists (select 1 from core.dosen where orang_id = v_calon and status in ('Aktif','')) then
    raise exception 'Calon pembimbing harus dosen aktif.' using errcode = '22023';
  end if;
  update sipintas.prgg_daftar set
    judul     = case when p_data ? 'judul'     then private.prgg_teks(p_data, 'judul', 500)      else judul end,
    deskripsi = case when p_data ? 'deskripsi' then private.prgg_teks(p_data, 'deskripsi', 3000) else deskripsi end,
    calon_pembimbing_id = v_calon
  where id = p_daftar;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_ajukan(p_daftar uuid, p_ajukan boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_kurang text[] := '{}'; v_n int; at record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not p_ajukan then
    if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat ditarik.' using errcode = '55000'; end if;
    update sipintas.prgg_daftar set status = 'draf', diajukan_at = null where id = p_daftar;
    return private.prgg_daftar_json(p_daftar);
  end if;
  if d.status not in ('draf','revisi') then raise exception 'Pengajuan sudah dikirim.' using errcode = '55000'; end if;
  select * into at from sipintas.prgg_daftar_atur where periode_id = d.periode_id;
  if not coalesce(at.tahap1_buka, false) then raise exception 'Pengajuan kelompok mandiri (Tahap I) sedang tidak dibuka.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status = 'diundang') then
    v_kurang := array_append(v_kurang, 'semua anggota yang diundang harus menerima/menolak (atau batalkan undangannya)');
  end if;
  select count(*) into v_n from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status in ('diterima','minta_keluar');
  if v_n < coalesce(at.anggota_min, 3) then
    v_kurang := array_append(v_kurang, format('minimal %s anggota bergabung (sekarang %s)', coalesce(at.anggota_min, 3), v_n));
  end if;
  if d.judul is null then v_kurang := array_append(v_kurang, 'tema/judul PRGG'); end if;
  if d.calon_pembimbing_id is null then v_kurang := array_append(v_kurang, 'calon dosen pembimbing'); end if;
  if array_length(v_kurang, 1) > 0 then
    raise exception 'Belum bisa diajukan, lengkapi: %.', array_to_string(v_kurang, '; ') using errcode = '22023';
  end if;
  update sipintas.prgg_daftar set status = 'diajukan', diajukan_at = now() where id = p_daftar;
  return private.prgg_daftar_json(p_daftar);
end $$;

create or replace function sipintas.prgg_daftar_hapus(p_daftar uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status = 'disetujui' then raise exception 'Kelompok yang sudah disetujui tidak dapat dihapus; hubungi admin PRGG.' using errcode = '55000'; end if;
  delete from sipintas.prgg_daftar where id = p_daftar;
end $$;

-- Bidding perorangan (Tahap II): p_pilihan = [ {tema_id, alasan}, ... ] berurutan prioritas; [] = tarik semua pilihan
create or replace function sipintas.prgg_bid_simpan(p_pilihan jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_per uuid := private.prgg_periode_daftar(); at record; r jsonb; i int := 0;
        v_tema uuid; v_no int; v_seen uuid[] := '{}';
begin
  if not private.prgg_hub_boleh() then raise exception 'Belum memiliki akses Pendaftaran PRGG.' using errcode = '42501'; end if;
  if not exists (select 1 from core.mahasiswa where orang_id = v_me) then raise exception 'Hanya mahasiswa yang dapat memilih tema.' using errcode = '42501'; end if;
  if p_pilihan is null or jsonb_typeof(p_pilihan) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  select * into at from sipintas.prgg_daftar_atur where periode_id = v_per;
  if v_per is null or not coalesce(at.tahap2_buka, false) then raise exception 'Bidding tema dosen (Tahap II) sedang tidak dibuka.' using errcode = '55000'; end if;
  perform pg_advisory_xact_lock(hashtext('prggdaftar' || v_me::text));
  if exists (select 1 from sipintas.prgg_bid where periode_id = v_per and mahasiswa_id = v_me and status = 'diterima') then
    raise exception 'Anda sudah ditempatkan pada tema dosen; pilihan tidak dapat diubah.' using errcode = '55000';
  end if;
  if jsonb_array_length(p_pilihan) > 0 then
    if private.prgg_daftar_aktif(v_me, v_per) is not null then
      raise exception 'Anda sudah tergabung dalam pengajuan kelompok (Tahap I). Keluar atau hapus pengajuan itu dulu.' using errcode = '23505';
    end if;
    v_no := private.prgg_sudah_berkelompok(v_me, v_per);
    if v_no is not null then raise exception 'Anda sudah tercatat di kelompok PRGG % periode ini.', v_no using errcode = '23505'; end if;
  end if;
  if jsonb_array_length(p_pilihan) > coalesce(at.bid_maks, 3) then
    raise exception 'Maksimal % pilihan tema.', coalesce(at.bid_maks, 3) using errcode = '22023';
  end if;
  delete from sipintas.prgg_bid where periode_id = v_per and mahasiswa_id = v_me;
  for r in select value from jsonb_array_elements(p_pilihan) loop
    i := i + 1;
    begin v_tema := (r ->> 'tema_id')::uuid; exception when others then raise exception 'Tema tidak valid.' using errcode = '22023'; end;
    if v_tema = any (v_seen) then raise exception 'Tema yang sama dipilih lebih dari sekali.' using errcode = '22023'; end if;
    v_seen := v_seen || v_tema;
    if not exists (select 1 from sipintas.prgg_tema t where t.id = v_tema and t.periode_id = v_per and t.aktif) then
      raise exception 'Tema pilihan ke-% tidak tersedia.', i using errcode = '22023';
    end if;
    if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = v_tema and d.status = 'disetujui') then
      raise exception 'Tema pilihan ke-% sudah terisi (kelompok sudah ditetapkan).', i using errcode = '22023';
    end if;
    insert into sipintas.prgg_bid (periode_id, tema_id, mahasiswa_id, prioritas, alasan)
    values (v_per, v_tema, v_me, i, private.prgg_teks(r, 'alasan', 500));
  end loop;
  return sipintas.prgg_hub_saya();
end $$;

-- Ketua mengisi tautan dokumen per mata kuliah (langsung ke prgg_tautan kelompok penilaian)
create or replace function sipintas.prgg_daftar_tautan(p_daftar uuid, p_mk_id integer, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_k text; v_v text;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang mengirim tautan dokumen.' using errcode = '42501'; end if;
  if d.status <> 'disetujui' or d.kelompok_id is null then raise exception 'Tautan dokumen diisi setelah kelompok disetujui.' using errcode = '55000'; end if;
  if not exists (select 1 from sipintas.prgg_mk where id = p_mk_id and periode_id = d.periode_id) then
    raise exception 'Mata kuliah tidak termasuk periode kelompok ini.' using errcode = '22023';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  insert into sipintas.prgg_tautan (kelompok_id, mk_id, periode_id) values (d.kelompok_id, p_mk_id, d.periode_id)
  on conflict (kelompok_id, mk_id) do nothing;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('link_proposal','link_lap_pendahuluan','link_lap_antara','link_lap_akhir','link_poster','link_produk') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023';
    end if;
    v_v := private.prgg_url(p_data, v_k);
    execute format('update sipintas.prgg_tautan set %I = $1 where kelompok_id = $2 and mk_id = $3 and %I is distinct from $1', v_k, v_k)
      using v_v, d.kelompok_id, p_mk_id;
  end loop;
  delete from sipintas.prgg_tautan t where t.kelompok_id = d.kelompok_id and t.mk_id = p_mk_id
    and coalesce(t.link_proposal, t.link_lap_pendahuluan, t.link_lap_antara, t.link_lap_akhir, t.link_poster, t.link_produk) is null;
  return private.prgg_daftar_json(p_daftar);
end $$;

-- ---------------------------------------------------------------- 6. log bimbingan
create or replace function sipintas.prgg_bimbingan_daftar(p_daftar uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.prgg_daftar_lihat(p_daftar) then raise exception 'Tidak diizinkan.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'mahasiswa_id', b.mahasiswa_id, 'nim', m.nim, 'nama', o.nama,
            'tanggal', b.tanggal, 'mk_id', b.mk_id, 'mk', mk.nama, 'topik', b.topik, 'link', b.link,
            'diperiksa_at', b.diperiksa_at, 'diperiksa_oleh', coalesce(dd.nama_gelar, po.nama), 'catatan_dosen', b.catatan_dosen,
            'updated_at', b.updated_at, 'milik_saya', b.mahasiswa_id = private.orang_saya())
            order by b.tanggal, b.created_at)
          from sipintas.prgg_bimbingan b join core.orang o on o.id = b.mahasiswa_id left join core.mahasiswa m on m.orang_id = b.mahasiswa_id
          left join sipintas.prgg_mk mk on mk.id = b.mk_id
          left join core.orang po on po.id = b.diperiksa_oleh left join core.dosen dd on dd.orang_id = b.diperiksa_oleh
          where b.daftar_id = p_daftar), '[]');
end $$;

-- Untuk formulir penilaian SIPINTAS (pembimbing / admin), lewat kelompok penilaian
create or replace function sipintas.prgg_bimbingan_kelompok(p_kelompok uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_daftar uuid;
begin
  select id into v_daftar from sipintas.prgg_daftar where kelompok_id = p_kelompok order by updated_at desc limit 1;
  if v_daftar is null or not private.prgg_daftar_lihat(v_daftar) then return null; end if;
  return jsonb_build_object('daftar_id', v_daftar, 'bimbingan', sipintas.prgg_bimbingan_daftar(v_daftar),
                            'boleh_periksa', private.prgg_daftar_admin() or private.prgg_admin() or private.prgg_daftar_pembimbing(v_daftar));
end $$;

create or replace function sipintas.prgg_bimbingan_simpan(p_daftar uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record; v_id uuid; v_tgl date; v_mk int; v_lama record;
begin
  select * into d from sipintas.prgg_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Hanya anggota kelompok yang dapat mengisi log bimbingan.' using errcode = '42501';
  end if;
  if d.status <> 'disetujui' then raise exception 'Log bimbingan diisi setelah kelompok disetujui.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  begin
    v_tgl := nullif(p_data ->> 'tanggal', '')::date;
    v_mk := nullif(p_data ->> 'mk_id', '')::int;
  exception when others then raise exception 'Tanggal atau mata kuliah tidak valid.' using errcode = '22023';
  end;
  if v_tgl is null then raise exception 'Tanggal bimbingan wajib diisi.' using errcode = '22023'; end if;
  if v_mk is not null and not exists (select 1 from sipintas.prgg_mk where id = v_mk and periode_id = d.periode_id) then
    raise exception 'Mata kuliah tidak termasuk periode kelompok ini.' using errcode = '22023';
  end if;
  if nullif(btrim(coalesce(p_data ->> 'topik', '')), '') is null then raise exception 'Topik/hasil bimbingan wajib diisi.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'topik') > 4000 then raise exception 'Topik/hasil bimbingan maksimal 4000 karakter.' using errcode = '22023'; end if;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is null then
    insert into sipintas.prgg_bimbingan (daftar_id, mahasiswa_id, mk_id, tanggal, topik, link)
    values (p_daftar, v_me, v_mk, v_tgl, btrim(p_data ->> 'topik'), private.prgg_url(p_data, 'link'));
  else
    select * into v_lama from sipintas.prgg_bimbingan where id = v_id and daftar_id = p_daftar;
    if not found or v_lama.mahasiswa_id <> v_me then raise exception 'Hanya pencatat yang dapat mengubah entri ini.' using errcode = '42501'; end if;
    if v_lama.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat diubah.' using errcode = '55000'; end if;
    update sipintas.prgg_bimbingan set mk_id = v_mk, tanggal = v_tgl, topik = btrim(p_data ->> 'topik'), link = private.prgg_url(p_data, 'link')
     where id = v_id;
  end if;
  return sipintas.prgg_bimbingan_daftar(p_daftar);
end $$;

create or replace function sipintas.prgg_bimbingan_hapus(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b record;
begin
  select * into b from sipintas.prgg_bimbingan where id = p_id;
  if not found or b.mahasiswa_id <> private.orang_saya() then raise exception 'Hanya pencatat yang dapat menghapus entri ini.' using errcode = '42501'; end if;
  if b.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat dihapus.' using errcode = '55000'; end if;
  delete from sipintas.prgg_bimbingan where id = p_id;
end $$;

create or replace function sipintas.prgg_bimbingan_periksa(p_id uuid, p_catatan text default null, p_periksa boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b record;
begin
  select * into b from sipintas.prgg_bimbingan where id = p_id;
  if not found then raise exception 'Entri tidak ditemukan.' using errcode = 'P0002'; end if;
  if not (private.prgg_daftar_admin() or private.prgg_admin() or private.prgg_daftar_pembimbing(b.daftar_id)) then
    raise exception 'Hanya dosen pembimbing kelompok ini yang dapat memeriksa log bimbingan.' using errcode = '42501';
  end if;
  if char_length(p_catatan) > 2000 then raise exception 'Catatan maksimal 2000 karakter.' using errcode = '22023'; end if;
  update sipintas.prgg_bimbingan set
    diperiksa_at = case when p_periksa then now() end, diperiksa_oleh = case when p_periksa then private.orang_saya() end,
    catatan_dosen = case when p_periksa then nullif(btrim(coalesce(p_catatan, '')), '') else catatan_dosen end
  where id = p_id;
  return sipintas.prgg_bimbingan_daftar(b.daftar_id);
end $$;

-- ---------------------------------------------------------------- 7. tema dosen (SIPINTAS -> PRGG -> Tema PRGG)
-- Dosen: tema miliknya di periode pendaftaran + peminat. Admin pendaftaran memakai prgg_daftar_admin_data.
create or replace function sipintas.prgg_tema_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_per uuid := private.prgg_periode_daftar();
begin
  if v_me is null or not exists (select 1 from core.dosen where orang_id = v_me) then
    raise exception 'Hanya dosen yang dapat memasang tema PRGG.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'periode', case when v_per is not null then private.prgg_atur_json(v_per) end,
    'tema', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'judul', t.judul, 'deskripsi', t.deskripsi, 'kbk', t.kbk,
               'kuota', t.kuota, 'aktif', t.aktif, 'updated_at', t.updated_at,
               'kelompok', (select jsonb_build_object('status', d.status, 'kelompok_no', k.no) from sipintas.prgg_daftar d
                             left join sipintas.prgg_kelompok k on k.id = d.kelompok_id where d.tema_id = t.id and d.status = 'disetujui' limit 1),
               'peminat', coalesce((select jsonb_agg(jsonb_build_object('nama', o.nama, 'nim', m.nim, 'prioritas', b.prioritas,
                              'alasan', b.alasan, 'status', b.status) order by b.prioritas, o.nama)
                            from sipintas.prgg_bid b join core.orang o on o.id = b.mahasiswa_id left join core.mahasiswa m on m.orang_id = b.mahasiswa_id
                            where b.tema_id = t.id), '[]'))
             order by t.created_at)
           from sipintas.prgg_tema t where t.dosen_id = v_me and t.periode_id = v_per), '[]'));
end $$;

-- Simpan tema: dosen (miliknya, saat pemasangan tema dibuka) atau verifikator (kapan saja, boleh menentukan dosen)
create or replace function sipintas.prgg_tema_simpan(p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_admin boolean := private.prgg_daftar_admin(); v_id uuid; t sipintas.prgg_tema; v_per uuid;
        v_dosen uuid; v_kuota int; v_judul text; v_maks int; v_k text;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('id','periode_id','dosen_id','judul','deskripsi','kbk','kuota','aktif') then
      raise exception 'Kolom "%" tidak dikenal.', v_k using errcode = '22023';
    end if;
  end loop;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is not null then
    select * into t from sipintas.prgg_tema where id = v_id for update;
    if not found then raise exception 'Tema tidak ditemukan.' using errcode = 'P0002'; end if;
    v_per := t.periode_id;
    if not v_admin and t.dosen_id <> v_me then raise exception 'Hanya pengusul tema atau admin yang dapat mengubahnya.' using errcode = '42501'; end if;
    if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = v_id and d.status = 'disetujui') then
      raise exception 'Kelompok untuk tema ini sudah ditetapkan; tema tidak dapat diubah.' using errcode = '55000';
    end if;
  else
    v_per := coalesce(nullif(p_data ->> 'periode_id', '')::uuid, private.prgg_periode_daftar());
    if v_per is null then raise exception 'Belum ada periode pendaftaran PRGG.' using errcode = '55000'; end if;
  end if;
  if private.prgg_periode_terkunci(v_per) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if not v_admin then
    if not exists (select 1 from core.dosen where orang_id = v_me) then raise exception 'Hanya dosen yang dapat memasang tema PRGG.' using errcode = '42501'; end if;
    if not coalesce((select tema_buka from sipintas.prgg_daftar_atur where periode_id = v_per), false) then
      raise exception 'Pemasangan tema PRGG sedang tidak dibuka.' using errcode = '55000';
    end if;
    v_dosen := v_me;
  else
    v_dosen := coalesce(nullif(p_data ->> 'dosen_id', '')::uuid, t.dosen_id, v_me);
    if not exists (select 1 from core.dosen where orang_id = v_dosen) then raise exception 'Pilih dosen pengusul.' using errcode = '22023'; end if;
  end if;
  v_judul := case when p_data ? 'judul' then private.prgg_teks(p_data, 'judul', 300) else t.judul end;
  if v_judul is null or char_length(v_judul) < 3 then raise exception 'Judul tema wajib diisi (min. 3 karakter).' using errcode = '22023'; end if;
  v_maks := coalesce((select anggota_maks from sipintas.prgg_daftar_atur where periode_id = v_per), 5);
  begin
    v_kuota := coalesce(nullif(p_data ->> 'kuota', '')::int, t.kuota, v_maks);
  exception when others then raise exception 'Kuota tidak valid.' using errcode = '22023';
  end;
  if v_kuota < 1 or v_kuota > v_maks then raise exception 'Kuota tema 1-% mahasiswa (maks. anggota kelompok).', v_maks using errcode = '22023'; end if;
  if v_id is null then
    insert into sipintas.prgg_tema (periode_id, dosen_id, judul, deskripsi, kbk, kuota, aktif, dibuat_oleh)
    values (v_per, v_dosen, v_judul, private.prgg_teks(p_data, 'deskripsi', 3000), private.prgg_teks(p_data, 'kbk', 100), v_kuota,
            coalesce((p_data ->> 'aktif')::boolean, true), v_me)
    returning id into v_id;
  else
    update sipintas.prgg_tema set dosen_id = v_dosen, judul = v_judul,
      deskripsi = case when p_data ? 'deskripsi' then private.prgg_teks(p_data, 'deskripsi', 3000) else deskripsi end,
      kbk = case when p_data ? 'kbk' then private.prgg_teks(p_data, 'kbk', 100) else kbk end,
      kuota = v_kuota, aktif = coalesce((p_data ->> 'aktif')::boolean, aktif)
    where id = v_id;
  end if;
  return (select to_jsonb(x) from sipintas.prgg_tema x where x.id = v_id);
end $$;

create or replace function sipintas.prgg_tema_hapus(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare t record;
begin
  select * into t from sipintas.prgg_tema where id = p_id for update;
  if not found then raise exception 'Tema tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.prgg_daftar_admin() then
    if t.dosen_id <> private.orang_saya() then raise exception 'Hanya pengusul tema atau admin.' using errcode = '42501'; end if;
    if not coalesce((select tema_buka from sipintas.prgg_daftar_atur where periode_id = t.periode_id), false) then
      raise exception 'Pemasangan tema PRGG sedang tidak dibuka.' using errcode = '55000';
    end if;
    if exists (select 1 from sipintas.prgg_bid where tema_id = p_id) then
      raise exception 'Tema ini sudah dipilih mahasiswa; nonaktifkan saja (atau minta admin menghapusnya).' using errcode = '55000';
    end if;
  end if;
  if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = p_id and d.status = 'disetujui') then
    raise exception 'Kelompok untuk tema ini sudah ditetapkan; batalkan penetapan dulu.' using errcode = '55000';
  end if;
  delete from sipintas.prgg_tema where id = p_id;
end $$;

-- ---------------------------------------------------------------- 8. RPC verifikator (SIPINTAS -> Admin PRGG -> Pendaftaran)
create or replace function sipintas.prgg_daftar_atur_simpan(p_periode uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_k text; a record;
begin
  if not private.prgg_daftar_admin() then raise exception 'Hanya verifikator pendaftaran PRGG (sementara: superadmin).' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_periode where id = p_periode) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('tahap1_buka','tema_buka','tahap2_buka','batas_tahap1','batas_tahap2','anggota_min','anggota_maks','bid_maks','catatan') then
      raise exception 'Kolom "%" tidak dikenal.', v_k using errcode = '22023';
    end if;
  end loop;
  insert into sipintas.prgg_daftar_atur (periode_id) values (p_periode) on conflict (periode_id) do nothing;
  select * into a from sipintas.prgg_daftar_atur where periode_id = p_periode;
  begin
    update sipintas.prgg_daftar_atur set
      tahap1_buka  = coalesce((p_data ->> 'tahap1_buka')::boolean, a.tahap1_buka),
      tema_buka    = coalesce((p_data ->> 'tema_buka')::boolean, a.tema_buka),
      tahap2_buka  = coalesce((p_data ->> 'tahap2_buka')::boolean, a.tahap2_buka),
      batas_tahap1 = case when p_data ? 'batas_tahap1' then nullif(p_data ->> 'batas_tahap1', '')::date else a.batas_tahap1 end,
      batas_tahap2 = case when p_data ? 'batas_tahap2' then nullif(p_data ->> 'batas_tahap2', '')::date else a.batas_tahap2 end,
      anggota_min  = coalesce(nullif(p_data ->> 'anggota_min', '')::int, a.anggota_min),
      anggota_maks = coalesce(nullif(p_data ->> 'anggota_maks', '')::int, a.anggota_maks),
      bid_maks     = coalesce(nullif(p_data ->> 'bid_maks', '')::int, a.bid_maks),
      catatan      = case when p_data ? 'catatan' then private.prgg_teks(p_data, 'catatan', 1000) else a.catatan end
    where periode_id = p_periode;
  exception
    when check_violation then raise exception 'Isian tidak valid: anggota min/maks 1-10 (maks >= min), pilihan tema 1-5.' using errcode = '22023';
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
      raise exception 'Format angka/tanggal tidak valid.' using errcode = '22023';
  end;
  return private.prgg_atur_json(p_periode);
end $$;

-- Data lengkap untuk tab Pendaftaran: pengaturan, usulan (Tahap I & hasil tema), tema + peminat, mahasiswa ber-bid
create or replace function sipintas.prgg_daftar_admin_data(p_periode uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.prgg_daftar_admin() then raise exception 'Hanya verifikator pendaftaran PRGG (sementara: superadmin).' using errcode = '42501'; end if;
  return jsonb_build_object(
    'periode', private.prgg_atur_json(p_periode),
    'daftar', coalesce((select jsonb_agg(private.prgg_daftar_json(d.id)
                 order by case d.status when 'diajukan' then 0 when 'revisi' then 1 when 'draf' then 2 when 'disetujui' then 3 else 4 end,
                          coalesce(d.diajukan_at, d.updated_at))
               from sipintas.prgg_daftar d where d.periode_id = p_periode), '[]'),
    'tema', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'judul', t.judul, 'deskripsi', t.deskripsi, 'kbk', t.kbk, 'kuota', t.kuota,
                 'aktif', t.aktif, 'dosen', private.prgg_dosen_json(t.dosen_id),
                 'daftar_id', (select d.id from sipintas.prgg_daftar d where d.tema_id = t.id and d.status = 'disetujui' limit 1),
                 'kelompok_no', (select k.no from sipintas.prgg_daftar d join sipintas.prgg_kelompok k on k.id = d.kelompok_id
                                  where d.tema_id = t.id and d.status = 'disetujui' limit 1),
                 'peminat', coalesce((select jsonb_agg(jsonb_build_object('mahasiswa_id', b.mahasiswa_id, 'nama', o.nama, 'nim', m.nim,
                                'prioritas', b.prioritas, 'alasan', b.alasan, 'status', b.status) order by b.prioritas, b.created_at)
                              from sipintas.prgg_bid b join core.orang o on o.id = b.mahasiswa_id left join core.mahasiswa m on m.orang_id = b.mahasiswa_id
                              where b.tema_id = t.id), '[]'))
               order by (select coalesce(dd.nama_gelar, o.nama) from core.orang o left join core.dosen dd on dd.orang_id = o.id where o.id = t.dosen_id), t.judul)
             from sipintas.prgg_tema t where t.periode_id = p_periode), '[]'),
    'peserta', coalesce((select jsonb_agg(x order by x ->> 'nama') from (
                 select jsonb_build_object('mahasiswa_id', b.mahasiswa_id, 'nama', o.nama, 'nim', m.nim,
                   'pilihan', jsonb_agg(jsonb_build_object('tema_id', b.tema_id, 'prioritas', b.prioritas, 'status', b.status) order by b.prioritas),
                   'ditempatkan', bool_or(b.status = 'diterima')) as x
                   from sipintas.prgg_bid b join core.orang o on o.id = b.mahasiswa_id left join core.mahasiswa m on m.orang_id = b.mahasiswa_id
                  where b.periode_id = p_periode group by b.mahasiswa_id, o.nama, m.nim) s), '[]'));
end $$;

-- Beban bimbingan PRGG per dosen di periode itu
create or replace function sipintas.prgg_daftar_beban(p_periode uuid)
returns table (orang_id uuid, kode text, nama text, kelompok_bimbingan int, usulan_menunggu int, tema_aktif int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.prgg_daftar_admin() then raise exception 'Tidak diizinkan.' using errcode = '42501'; end if;
  return query
    select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama),
           (select count(distinct p.kelompok_id) from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
              join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
             where k.kode = 'pembimbing' and p.penilai_id = d.orang_id and kl.periode_id = p_periode)::int,
           (select count(*) from sipintas.prgg_daftar x where x.periode_id = p_periode and x.calon_pembimbing_id = d.orang_id
              and x.status in ('diajukan','revisi'))::int,
           (select count(*) from sipintas.prgg_tema t where t.periode_id = p_periode and t.dosen_id = d.orang_id and t.aktif
              and not exists (select 1 from sipintas.prgg_daftar y where y.tema_id = t.id and y.status = 'disetujui'))::int
      from core.dosen d join core.orang o on o.id = d.orang_id
     where d.status in ('Aktif','') and o.aktif
     order by 4 desc, 3;
end $$;

-- Putuskan usulan Tahap I: setujui (pembimbing = calon atau dosen lain), revisi (catatan wajib), tolak (catatan wajib)
create or replace function sipintas.prgg_daftar_putuskan(p_daftar uuid, p_aksi text, p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_pemb uuid; v_cat text; v_n int; warn jsonb := '[]';
begin
  if not private.prgg_daftar_admin() then raise exception 'Hanya verifikator pendaftaran PRGG (sementara: superadmin).' using errcode = '42501'; end if;
  select * into d from sipintas.prgg_daftar where id = p_daftar for update;
  if not found then raise exception 'Pengajuan tidak ditemukan.' using errcode = 'P0002'; end if;
  p_data := coalesce(p_data, '{}');
  v_cat := private.prgg_teks(p_data, 'catatan', 1000);
  if p_aksi in ('revisi','tolak') then
    if d.status not in ('diajukan','revisi','draf') then raise exception 'Pengajuan ini sudah diputus.' using errcode = '55000'; end if;
    if v_cat is null then raise exception 'Catatan/alasan wajib diisi.' using errcode = '22023'; end if;
    update sipintas.prgg_daftar set status = case p_aksi when 'revisi' then 'revisi' else 'ditolak' end, catatan_admin = v_cat,
           diputus_oleh = private.orang_saya(), diputus_at = now() where id = p_daftar;
    return private.prgg_daftar_json(p_daftar);
  end if;
  if p_aksi <> 'setujui' then raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023'; end if;
  if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat disetujui.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.prgg_daftar_anggota where daftar_id = p_daftar and status = 'diundang') then
    raise exception 'Masih ada undangan anggota yang belum dijawab.' using errcode = '55000';
  end if;
  begin v_pemb := coalesce(nullif(p_data ->> 'pembimbing_id', '')::uuid, d.calon_pembimbing_id);
  exception when others then raise exception 'Dosen pembimbing tidak valid.' using errcode = '22023'; end;
  if v_pemb is null or not exists (select 1 from core.dosen where orang_id = v_pemb) then raise exception 'Tentukan dosen pembimbing.' using errcode = '22023'; end if;
  select count(*) into v_n from sipintas.prgg_mk where periode_id = d.periode_id;
  if v_n = 0 then raise exception 'Periode PRGG ini belum punya mata kuliah.' using errcode = '55000'; end if;
  update sipintas.prgg_daftar set status = 'disetujui', pembimbing_id = v_pemb, catatan_admin = v_cat,
         diputus_oleh = private.orang_saya(), diputus_at = now() where id = p_daftar;
  perform private.prgg_daftar_jadikan_kelompok(p_daftar, v_pemb);
  set constraints sipintas.trg_prgg_peran_unik immediate;
  if v_pemb is distinct from d.calon_pembimbing_id then
    warn := warn || jsonb_build_object('pesan', 'Dosen pembimbing dialihkan ke dosen lain (bukan calon yang diajukan mahasiswa).');
  end if;
  return private.prgg_daftar_json(p_daftar) || jsonb_build_object('peringatan', warn);
end $$;

-- Tetapkan kelompok untuk satu tema dosen (Tahap II): mahasiswa terpilih (peminat atau mahasiswa lain yang belum
-- berkelompok), ketua, pembimbing (bawaan: dosen pengusul). Pilihan tema lain mahasiswa itu menjadi "tidak".
create or replace function sipintas.prgg_tema_tetapkan(p_tema uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare t record; v_mhs uuid[]; v_ketua uuid; v_pemb uuid; v_id uuid; x uuid; i int := 0; v_no int; v_maks int; warn jsonb := '[]';
begin
  if not private.prgg_daftar_admin() then raise exception 'Hanya verifikator pendaftaran PRGG (sementara: superadmin).' using errcode = '42501'; end if;
  select * into t from sipintas.prgg_tema where id = p_tema for update;
  if not found then raise exception 'Tema tidak ditemukan.' using errcode = 'P0002'; end if;
  if exists (select 1 from sipintas.prgg_daftar d where d.tema_id = p_tema and d.status = 'disetujui') then
    raise exception 'Kelompok untuk tema ini sudah ditetapkan.' using errcode = '55000';
  end if;
  begin
    select array_agg(distinct v::uuid) into v_mhs from jsonb_array_elements_text(coalesce(p_data -> 'mahasiswa', '[]')) v;
    v_ketua := nullif(p_data ->> 'ketua_id', '')::uuid;
    v_pemb := coalesce(nullif(p_data ->> 'pembimbing_id', '')::uuid, t.dosen_id);
  exception when others then raise exception 'Format tidak valid.' using errcode = '22023';
  end;
  if coalesce(array_length(v_mhs, 1), 0) = 0 then raise exception 'Pilih mahasiswa untuk tema ini.' using errcode = '22023'; end if;
  v_maks := coalesce((select anggota_maks from sipintas.prgg_daftar_atur where periode_id = t.periode_id), 5);
  if array_length(v_mhs, 1) > v_maks then raise exception 'Maksimal % mahasiswa per kelompok.', v_maks using errcode = '22023'; end if;
  if array_length(v_mhs, 1) > t.kuota then
    warn := warn || jsonb_build_object('pesan', format('Jumlah mahasiswa (%s) melebihi kuota tema (%s).', array_length(v_mhs, 1), t.kuota));
  end if;
  v_ketua := coalesce(v_ketua, v_mhs[1]);
  if not v_ketua = any (v_mhs) then raise exception 'Ketua harus salah satu mahasiswa terpilih.' using errcode = '22023'; end if;
  if not exists (select 1 from core.dosen where orang_id = v_pemb) then raise exception 'Tentukan dosen pembimbing.' using errcode = '22023'; end if;
  foreach x in array v_mhs loop
    if not exists (select 1 from core.mahasiswa where orang_id = x) then raise exception 'Ada pilihan yang bukan mahasiswa.' using errcode = '22023'; end if;
    if private.prgg_daftar_aktif(x, t.periode_id) is not null then
      raise exception '% sudah tergabung dalam kelompok/pengajuan PRGG lain.', (select nim from core.mahasiswa where orang_id = x) using errcode = '23505';
    end if;
    v_no := private.prgg_sudah_berkelompok(x, t.periode_id);
    if v_no is not null then
      raise exception '% sudah tercatat di kelompok PRGG %.', (select nim from core.mahasiswa where orang_id = x), v_no using errcode = '23505';
    end if;
  end loop;
  insert into sipintas.prgg_daftar (periode_id, sumber, tema_id, ketua_id, status, judul, deskripsi, calon_pembimbing_id, pembimbing_id,
                                    catatan_admin, diajukan_at, diputus_oleh, diputus_at)
  values (t.periode_id, 'tema', p_tema, v_ketua, 'disetujui', t.judul, t.deskripsi, t.dosen_id, v_pemb,
          private.prgg_teks(coalesce(p_data, '{}'), 'catatan', 1000), now(), private.orang_saya(), now())
  returning id into v_id;
  insert into sipintas.prgg_daftar_anggota (daftar_id, mahasiswa_id, status, urutan, direspons_at)
  select v_id, m, 'diterima', (case when m = v_ketua then 0 else 1 end) + row_number() over (), now() from unnest(v_mhs) m;
  -- hasil bidding: terpilih = diterima (tema ini) / tidak (tema lain)
  update sipintas.prgg_bid set status = case when tema_id = p_tema then 'diterima' else 'tidak' end
   where periode_id = t.periode_id and mahasiswa_id = any (v_mhs);
  -- pengajuan/undangan lain yang masih menunggu untuk mahasiswa terpilih ditolak otomatis
  update sipintas.prgg_daftar_anggota x set status = 'ditolak', direspons_at = now()
    from sipintas.prgg_daftar d where d.id = x.daftar_id and d.periode_id = t.periode_id and x.daftar_id <> v_id
     and x.mahasiswa_id = any (v_mhs) and x.status = 'diundang';
  perform private.prgg_daftar_jadikan_kelompok(v_id, v_pemb);
  set constraints sipintas.trg_prgg_peran_unik immediate;
  if v_pemb is distinct from t.dosen_id then
    warn := warn || jsonb_build_object('pesan', 'Dosen pembimbing dialihkan dari pengusul tema.');
  end if;
  return private.prgg_daftar_json(v_id) || jsonb_build_object('peringatan', warn);
end $$;

-- Batalkan penetapan tema (selama belum ada nilai): kelompok penilaian & pengajuan dihapus, pilihan kembali "menunggu"
create or replace function sipintas.prgg_tema_batal(p_tema uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_mhs uuid[];
begin
  if not private.prgg_daftar_admin() then raise exception 'Hanya verifikator pendaftaran PRGG (sementara: superadmin).' using errcode = '42501'; end if;
  select * into d from sipintas.prgg_daftar where tema_id = p_tema and status = 'disetujui' for update;
  if not found then raise exception 'Tema ini belum punya kelompok yang ditetapkan.' using errcode = 'P0002'; end if;
  if d.kelompok_id is not null and exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                                           where p.kelompok_id = d.kelompok_id) then
    raise exception 'Kelompok ini sudah punya nilai; penetapan tidak dapat dibatalkan.' using errcode = '55000';
  end if;
  select array_agg(mahasiswa_id) into v_mhs from sipintas.prgg_daftar_anggota where daftar_id = d.id;
  if d.kelompok_id is not null then
    delete from sipintas.prgg_tautan where kelompok_id = d.kelompok_id;
    delete from sipintas.prgg_kelompok where id = d.kelompok_id;
  end if;
  delete from sipintas.prgg_daftar where id = d.id;
  update sipintas.prgg_bid set status = 'menunggu' where periode_id = d.periode_id and mahasiswa_id = any (v_mhs);
  return jsonb_build_object('dibatalkan', true, 'mahasiswa', coalesce(array_length(v_mhs, 1), 0));
end $$;

-- ---------------------------------------------------------------- 9. hak eksekusi
do $$
declare f text;
begin
  foreach f in array array[
    'sipintas.hub_mhs_saya()', 'sipintas.prgg_hub_saya()', 'sipintas.prgg_hub_dosen()', 'sipintas.prgg_hub_tema()',
    'sipintas.prgg_daftar_buat()', 'sipintas.prgg_daftar_undang(uuid, text)', 'sipintas.prgg_daftar_batal_undang(uuid, uuid)',
    'sipintas.prgg_daftar_respons(uuid, boolean)', 'sipintas.prgg_daftar_kunci(uuid, boolean)', 'sipintas.prgg_daftar_minta_keluar(uuid, boolean)',
    'sipintas.prgg_daftar_putus_keluar(uuid, uuid, boolean)', 'sipintas.prgg_daftar_serah_ketua(uuid, uuid)',
    'sipintas.prgg_daftar_simpan(uuid, jsonb)', 'sipintas.prgg_daftar_ajukan(uuid, boolean)', 'sipintas.prgg_daftar_hapus(uuid)',
    'sipintas.prgg_bid_simpan(jsonb)', 'sipintas.prgg_daftar_tautan(uuid, integer, jsonb)',
    'sipintas.prgg_bimbingan_daftar(uuid)', 'sipintas.prgg_bimbingan_kelompok(uuid)', 'sipintas.prgg_bimbingan_simpan(uuid, jsonb)',
    'sipintas.prgg_bimbingan_hapus(uuid)', 'sipintas.prgg_bimbingan_periksa(uuid, text, boolean)',
    'sipintas.prgg_tema_saya()', 'sipintas.prgg_tema_simpan(jsonb)', 'sipintas.prgg_tema_hapus(uuid)',
    'sipintas.prgg_daftar_atur_simpan(uuid, jsonb)', 'sipintas.prgg_daftar_admin_data(uuid)', 'sipintas.prgg_daftar_beban(uuid)',
    'sipintas.prgg_daftar_putuskan(uuid, text, jsonb)', 'sipintas.prgg_tema_tetapkan(uuid, jsonb)', 'sipintas.prgg_tema_batal(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
grant execute on all functions in schema sipintas, private to service_role;
