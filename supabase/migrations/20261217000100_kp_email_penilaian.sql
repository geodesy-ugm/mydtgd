-- =====================================================================
-- SIPINTAS KP - Email terima kasih penilaian dosen pembimbing + tanggal penilaian dosen (17 Des 2026)
-- Jalankan SETELAH 20261208001000_kp_hub_pendaftaran.sql. Aman dijalankan ulang.
--
-- Permintaan Sekprodi (Pak Cecep) via Calvin:
--   * Setelah dosen pembimbing (Geodesi) mengirim & mengunci nilai KP, akun departemen mengirim email terima kasih
--     ke dosen tsb.: nama mahasiswa kelompok, lokasi/instansi KP, tanggal penilaian, judul realisasi, dan nilai dosen
--     pembimbing per mahasiswa. CC ke tendik admin KP (sigitm@ugm.ac.id). Bukti untuk honorarium pembimbing.
--   * Admin KP bisa menyalakan/mematikan email ini (bawaan: MATI sampai GAS pengirim terpasang).
-- Desain (pola Pesan Ruang / SIGMA, pedoman bagian 3.3):
--   * Trigger pada kp_penilaian (dikunci false -> true, komponen 'pembimbing', dikirim oleh pembimbing sendiri
--     [sumber = 'sipintas']) memasukkan email ke antrean sipintas.kp_email_antrean dengan isi tersalin (snapshot).
--     Nilai yang dikirim admin atas nama dosen tidak memicu email. Kirim ulang setelah buka kunci = email "pembaruan".
--     Kegagalan menyusun antrean TIDAK menggagalkan pengiriman nilai (hanya WARNING).
--   * GAS di akun official menarik antrean lewat gerbang.kp_email_ambil (bertoken, hash saja di DB), mengirim lewat
--     MailApp, lalu melapor ke gerbang.kp_email_lapor. Browser tidak pernah mengirim isi email.
-- Juga: kp_rekap.tanggal_penilaian kini = tanggal penilaian DOSEN PEMBIMBING (sebelumnya tanggal terakhir dosen
--   atau instansi) - dipakai kolom "Tanggal Penilaian" di CSV Rekap untuk honorarium.
-- =====================================================================

-- ---------------------------------------------------------------- 1. tabel
create table if not exists sipintas.kp_email_pengaturan (
  id            smallint primary key default 1 check (id = 1),
  aktif         boolean not null default false,
  cc            text[] not null default array['sigitm@ugm.ac.id'],
  balas_ke      text default 'sigitm@ugm.ac.id',
  nama_pengirim text not null default 'Departemen Teknik Geodesi UGM',
  url_aplikasi  text not null default 'https://sms.ft.ugm.ac.id/dtgd/sipintas/index.html#/kp',
  diubah_oleh   text,
  diubah_at     timestamptz
);
insert into sipintas.kp_email_pengaturan (id) values (1) on conflict (id) do nothing;

create table if not exists private.kp_email_gerbang (
  id             smallint primary key default 1 check (id = 1),
  token_hash     text,
  dibuat_at      timestamptz,
  dibuat_oleh    text,
  kontak_at      timestamptz,
  kuota_sisa     integer,
  versi_gas      text,
  galat_terakhir text
);
insert into private.kp_email_gerbang (id) values (1) on conflict (id) do nothing;

create table if not exists sipintas.kp_email_antrean (
  id            bigint generated always as identity primary key,
  penilaian_id  uuid references sipintas.kp_penilaian(id) on delete set null,
  kelompok_id   uuid references sipintas.kp_kelompok(id) on delete set null,
  jenis         text not null default 'baru' check (jenis in ('baru','pembaruan')),
  kepada        text not null check (kepada like '%@%'),
  cc            text[] not null default '{}',
  balas_ke      text,
  data          jsonb not null,
  status        text not null default 'antre' check (status in ('antre','proses','terkirim','gagal','batal')),
  percobaan     integer not null default 0,
  galat         text,
  dibuat_at     timestamptz not null default now(),
  dibuat_oleh   text,
  diklaim_at    timestamptz,
  dikirim_at    timestamptz
);
create index if not exists kp_email_antrean_status on sipintas.kp_email_antrean (status, id);
create index if not exists kp_email_antrean_penilaian on sipintas.kp_email_antrean (penilaian_id);

alter table sipintas.kp_email_pengaturan enable row level security;
alter table sipintas.kp_email_antrean    enable row level security;
alter table private.kp_email_gerbang     enable row level security;
revoke all on sipintas.kp_email_pengaturan, sipintas.kp_email_antrean from public, anon, authenticated;
revoke all on private.kp_email_gerbang from public, anon, authenticated;
grant all on sipintas.kp_email_pengaturan, sipintas.kp_email_antrean to service_role;

drop trigger if exists trg_audit on sipintas.kp_email_pengaturan;
create trigger trg_audit after insert or update or delete on sipintas.kp_email_pengaturan
  for each row execute function private.catat_audit();

-- ---------------------------------------------------------------- 2. isi email (snapshot)
create or replace function private.kp_email_data(p_penilaian_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with p as (
    select p.id, p.kelompok_id, p.komponen_id, p.tanggal, p.dikirim_at, k.kode, k.bobot, k.peran_penilai,
           kl.no, kl.instansi, kl.alamat_instansi, kl.tanggal_mulai, kl.tanggal_selesai, kl.judul_realisasi, kl.judul_usulan,
           kl.pembimbing_id, per.kode as periode
    from sipintas.kp_penilaian p
    join sipintas.kp_komponen k on k.id = p.komponen_id
    join sipintas.kp_kelompok kl on kl.id = p.kelompok_id
    join sipintas.kp_periode per on per.id = kl.periode_id
    where p.id = p_penilaian_id),
  nil as (
    select n.mahasiswa_id, round(sum(b.bobot * n.skor) / nullif(sum(b.bobot), 0), 2) as nilai
    from sipintas.kp_nilai n join sipintas.kp_butir b on b.id = n.butir_id
    where n.penilaian_id = p_penilaian_id group by n.mahasiswa_id)
  select jsonb_build_object(
    'periode', p.periode, 'kelompok_no', p.no, 'instansi', p.instansi, 'alamat_instansi', p.alamat_instansi,
    'tanggal_mulai', p.tanggal_mulai, 'tanggal_selesai', p.tanggal_selesai,
    'judul_realisasi', p.judul_realisasi, 'judul_usulan', p.judul_usulan,
    'tanggal_penilaian', coalesce(p.tanggal, (p.dikirim_at at time zone 'Asia/Jakarta')::date),
    'komponen', coalesce(p.peran_penilai, 'Dosen Pembimbing'), 'bobot', p.bobot,
    'dosen', jsonb_build_object('nama', coalesce(d.nama_gelar, od.nama), 'kode', d.kode_dosen),
    'mahasiswa', coalesce((
      select jsonb_agg(jsonb_build_object('nim', m.nim, 'nama', o.nama, 'nilai', nil.nilai) order by a.urutan nulls last, o.nama)
      from sipintas.kp_anggota a
      join core.orang o on o.id = a.mahasiswa_id
      left join core.mahasiswa m on m.orang_id = a.mahasiswa_id
      left join nil on nil.mahasiswa_id = a.mahasiswa_id
      where a.kelompok_id = p.kelompok_id and a.status = 'aktif'), '[]'::jsonb),
    'url', (select g.url_aplikasi from sipintas.kp_email_pengaturan g where g.id = 1))
  from p
  left join core.dosen d on d.orang_id = p.pembimbing_id
  left join core.orang od on od.id = p.pembimbing_id
$$;

-- Masukkan email ke antrean. p_paksa = true -> abaikan sakelar aktif (dipakai admin "Kirim ulang"/uji).
-- Mengembalikan id antrean, atau null bila tidak diantrekan (mati / bukan komponen dosen / dosen tanpa email).
create or replace function private.kp_email_antrekan(p_penilaian_id uuid, p_paksa boolean default false)
returns bigint language plpgsql volatile security definer set search_path = '' as $$
declare g sipintas.kp_email_pengaturan; v record; v_id bigint; v_jenis text;
begin
  select * into g from sipintas.kp_email_pengaturan where id = 1;
  if not found or (not g.aktif and not p_paksa) then return null; end if;
  select p.id, p.kelompok_id, p.dikunci, k.kode, lower(o.email) as email
    into v
  from sipintas.kp_penilaian p
  join sipintas.kp_komponen k on k.id = p.komponen_id
  join sipintas.kp_kelompok kl on kl.id = p.kelompok_id
  left join core.orang o on o.id = kl.pembimbing_id
  where p.id = p_penilaian_id;
  if not found or v.kode <> 'pembimbing' or not v.dikunci or v.email is null then return null; end if;

  -- email lama yang belum sempat terkirim untuk penilaian ini diganti yang terbaru
  update sipintas.kp_email_antrean set status = 'batal', galat = 'Digantikan pengiriman nilai yang lebih baru'
  where penilaian_id = p_penilaian_id and status = 'antre';
  v_jenis := case when exists (select 1 from sipintas.kp_email_antrean a
                               where a.penilaian_id = p_penilaian_id and a.status in ('terkirim','proses')) then 'pembaruan' else 'baru' end;

  insert into sipintas.kp_email_antrean (penilaian_id, kelompok_id, jenis, kepada, cc, balas_ke, data, dibuat_oleh)
  values (p_penilaian_id, v.kelompok_id, v_jenis, v.email,
          coalesce((select array_agg(distinct c) from unnest(g.cc) c where c is not null and c <> v.email), '{}'),
          g.balas_ke, private.kp_email_data(p_penilaian_id), private.email_saya())
  returning id into v_id;
  return v_id;
end $$;

-- Trigger: nilai dosen pembimbing baru saja dikirim & dikunci oleh pembimbingnya sendiri.
create or replace function private.kp_email_trg()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.dikunci and not coalesce(old.dikunci, false) and new.sumber = 'sipintas' then
    begin
      perform private.kp_email_antrekan(new.id);
    exception when others then
      raise warning 'Email penilaian KP tidak diantrekan: %', sqlerrm;   -- nilai tetap tersimpan
    end;
  end if;
  return null;
end $$;

drop trigger if exists trg_kp_email on sipintas.kp_penilaian;
create trigger trg_kp_email after update of dikunci on sipintas.kp_penilaian
  for each row execute function private.kp_email_trg();

-- ---------------------------------------------------------------- 3. RPC admin KP
create or replace function private.kp_email_cek_alamat(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := lower(btrim(coalesce(p, '')));
begin
  if v = '' then return null; end if;
  if v !~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$' or length(v) > 120 then
    raise exception 'Alamat email "%" tidak valid.', p using errcode = '22023';
  end if;
  return v;
end $$;

create or replace function sipintas.kp_email_admin(p_batas int default 100)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g sipintas.kp_email_pengaturan; t private.kp_email_gerbang;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  select * into g from sipintas.kp_email_pengaturan where id = 1;
  select * into t from private.kp_email_gerbang where id = 1;
  return jsonb_build_object(
    'pengaturan', jsonb_build_object('aktif', g.aktif, 'cc', to_jsonb(g.cc), 'balas_ke', g.balas_ke, 'nama_pengirim', g.nama_pengirim,
                                     'url_aplikasi', g.url_aplikasi, 'diubah_oleh', g.diubah_oleh, 'diubah_at', g.diubah_at),
    'gerbang', jsonb_build_object('ada_token', t.token_hash is not null, 'dibuat_at', t.dibuat_at, 'dibuat_oleh', t.dibuat_oleh,
                                  'kontak_at', t.kontak_at, 'kuota_sisa', t.kuota_sisa, 'versi_gas', t.versi_gas, 'galat_terakhir', t.galat_terakhir),
    'jumlah', (select jsonb_build_object(
                 'antre', count(*) filter (where status in ('antre','proses')),
                 'terkirim', count(*) filter (where status = 'terkirim'),
                 'gagal', count(*) filter (where status = 'gagal'),
                 'batal', count(*) filter (where status = 'batal'))
               from sipintas.kp_email_antrean),
    'antrean', coalesce((
      select jsonb_agg(x order by x.id desc) from (
        select a.id, a.jenis, a.kepada, to_jsonb(a.cc) as cc, a.status, a.percobaan, a.galat, a.dibuat_at, a.dikirim_at,
               a.penilaian_id, a.data -> 'dosen' ->> 'nama' as dosen, a.data ->> 'periode' as periode,
               (a.data ->> 'kelompok_no')::int as kelompok_no, a.data ->> 'instansi' as instansi,
               a.data ->> 'tanggal_penilaian' as tanggal_penilaian, jsonb_array_length(coalesce(a.data -> 'mahasiswa', '[]')) as jumlah_mhs,
               a.data
        from sipintas.kp_email_antrean a order by a.id desc limit least(greatest(coalesce(p_batas, 100), 1), 500)) x), '[]'::jsonb));
end $$;

-- p = { aktif, cc: [..] | "a, b", balas_ke, nama_pengirim, url_aplikasi } - kunci yang tidak dikirim tidak berubah
create or replace function sipintas.kp_email_atur(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_cc text[]; c text; v_url text;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if p ? 'cc' then
    v_cc := '{}';
    for c in select btrim(x) from (
        select jsonb_array_elements_text(p -> 'cc') x where jsonb_typeof(p -> 'cc') = 'array'
        union all
        select regexp_split_to_table(p ->> 'cc', '[,;\s]+') where jsonb_typeof(p -> 'cc') = 'string') s loop
      c := private.kp_email_cek_alamat(c);
      if c is not null and not c = any(v_cc) then v_cc := v_cc || c; end if;
    end loop;
    if cardinality(v_cc) > 5 then raise exception 'CC paling banyak 5 alamat.' using errcode = '22023'; end if;
  end if;
  if p ? 'url_aplikasi' then
    v_url := nullif(btrim(p ->> 'url_aplikasi'), '');
    if v_url is null or v_url !~* '^https://' or length(v_url) > 300 then
      raise exception 'URL aplikasi harus diawali https://' using errcode = '22023';
    end if;
  end if;
  if p ? 'nama_pengirim' and (nullif(btrim(p ->> 'nama_pengirim'), '') is null or length(p ->> 'nama_pengirim') > 80) then
    raise exception 'Nama pengirim wajib diisi (maks. 80 karakter).' using errcode = '22023';
  end if;
  update sipintas.kp_email_pengaturan set
    aktif         = case when p ? 'aktif' then coalesce((p ->> 'aktif')::boolean, aktif) else aktif end,
    cc            = case when p ? 'cc' then v_cc else cc end,
    balas_ke      = case when p ? 'balas_ke' then private.kp_email_cek_alamat(p ->> 'balas_ke') else balas_ke end,
    nama_pengirim = case when p ? 'nama_pengirim' then btrim(p ->> 'nama_pengirim') else nama_pengirim end,
    url_aplikasi  = coalesce(v_url, url_aplikasi),
    diubah_oleh   = private.email_saya(),
    diubah_at     = now()
  where id = 1;
  return sipintas.kp_email_admin(1) -> 'pengaturan';
end $$;

-- Kirim ulang: email gagal/terkirim/batal masuk antrean lagi dengan isi TERBARU (nilai & data kelompok sekarang).
create or replace function sipintas.kp_email_kirim_ulang(p_id bigint)
returns bigint language plpgsql volatile security definer set search_path = '' as $$
declare a sipintas.kp_email_antrean; v_id bigint;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  select * into a from sipintas.kp_email_antrean where id = p_id for update;
  if not found then raise exception 'Email tidak ditemukan.' using errcode = 'P0002'; end if;
  if a.status in ('antre','proses') then raise exception 'Email ini masih dalam antrean.' using errcode = '55000'; end if;
  if a.penilaian_id is not null then
    v_id := private.kp_email_antrekan(a.penilaian_id, true);
  end if;
  if v_id is null then   -- penilaian dihapus / dibuka kuncinya -> kirim ulang isi lama apa adanya
    if a.penilaian_id is not null and not exists (select 1 from sipintas.kp_penilaian p where p.id = a.penilaian_id and p.dikunci) then
      raise exception 'Nilai dosen kelompok ini sedang dibuka kuncinya. Email akan terkirim lagi saat dosen mengirim ulang nilai.' using errcode = '55000';
    end if;
    insert into sipintas.kp_email_antrean (penilaian_id, kelompok_id, jenis, kepada, cc, balas_ke, data, dibuat_oleh)
    values (a.penilaian_id, a.kelompok_id, a.jenis, a.kepada, a.cc, a.balas_ke, a.data, private.email_saya())
    returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function sipintas.kp_email_batal(p_id bigint)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  update sipintas.kp_email_antrean set status = 'batal', galat = 'Dibatalkan admin (' || coalesce(private.email_saya(), '?') || ')'
  where id = p_id and status in ('antre','gagal');
  if not found then raise exception 'Hanya email yang masih antre atau gagal yang bisa dibatalkan.' using errcode = '55000'; end if;
end $$;

-- Token GAS baru (hanya ditampilkan sekali; token lama langsung tidak berlaku). Admin KP.
create or replace function sipintas.kp_email_buat_token()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  v_token := 'kpe_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  update private.kp_email_gerbang set token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
         dibuat_at = now(), dibuat_oleh = private.email_saya()
  where id = 1;
  return v_token;
end $$;

-- Dosen pembimbing (atau admin): apakah email terima kasih untuk penilaian ini baru saja masuk antrean? (untuk pesan di formulir)
create or replace function sipintas.kp_email_status_penilaian(p_penilaian_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('antre', a.id is not null, 'kepada', a.kepada, 'cc', to_jsonb(a.cc))
  from (select 1) x
  left join lateral (
    select e.id, e.kepada, e.cc from sipintas.kp_email_antrean e
    where e.penilaian_id = p_penilaian_id and e.status in ('antre','proses','terkirim') and e.dibuat_at > now() - interval '10 minutes'
      and (private.kp_admin() or e.kepada = private.email_saya())
    order by e.id desc limit 1) a on true
$$;

-- ---------------------------------------------------------------- 4. gerbang GAS (anon, bertoken)
create or replace function private.kp_email_cek_token(p_token text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_hash text;
begin
  select token_hash into v_hash from private.kp_email_gerbang where id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
end $$;

create or replace function gerbang.kp_email_ambil(p_token text, p_kuota int, p_maks int default 20, p_versi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v jsonb; g sipintas.kp_email_pengaturan; v_sisa int := greatest(coalesce(p_kuota, 0), 0);
begin
  perform private.kp_email_cek_token(p_token);
  update private.kp_email_gerbang set kontak_at = now(), kuota_sisa = p_kuota, versi_gas = coalesce(left(p_versi, 40), versi_gas) where id = 1;
  update sipintas.kp_email_antrean set status = 'antre' where status = 'proses' and diklaim_at < now() - interval '15 minutes';
  update sipintas.kp_email_antrean set status = 'gagal', galat = coalesce(galat, 'Gagal 5 kali') where status = 'antre' and percobaan >= 5;

  with c as (
    select a.id, sum(1 + cardinality(a.cc)) over (order by a.id) kumulatif
    from sipintas.kp_email_antrean a where a.status = 'antre' order by a.id limit least(greatest(coalesce(p_maks, 20), 1), 50)
  ), pilih as (
    select a.id from sipintas.kp_email_antrean a join c on c.id = a.id where c.kumulatif <= v_sisa for update of a skip locked
  ), u as (
    update sipintas.kp_email_antrean a set status = 'proses', diklaim_at = now(), percobaan = a.percobaan + 1
    from pilih where a.id = pilih.id
    returning a.id, a.jenis, a.kepada, a.cc, a.balas_ke, a.data
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'jenis', u.jenis, 'kepada', u.kepada, 'cc', to_jsonb(u.cc),
                                               'balas_ke', u.balas_ke, 'data', u.data) order by u.id), '[]')
  into v from u;

  select * into g from sipintas.kp_email_pengaturan where id = 1;
  return jsonb_build_object('ada', jsonb_array_length(v) > 0, 'email', v,
    'pengaturan', jsonb_build_object('nama_pengirim', g.nama_pengirim, 'url_aplikasi', g.url_aplikasi),
    'alasan', case when jsonb_array_length(v) = 0 then
                case when exists (select 1 from sipintas.kp_email_antrean where status = 'antre') then 'kuota tidak cukup' else 'antrean kosong' end end);
end $$;

create or replace function gerbang.kp_email_lapor(p_token text, p_hasil jsonb, p_kuota int default null, p_galat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ok int; v_gagal int;
begin
  perform private.kp_email_cek_token(p_token);
  if p_hasil is null or jsonb_typeof(p_hasil) <> 'array' or jsonb_array_length(p_hasil) > 200 then
    raise exception 'Hasil tidak valid.' using errcode = '22023';
  end if;
  with h as (select (x ->> 'id')::bigint id, coalesce((x ->> 'ok')::boolean, false) ok, left(x ->> 'galat', 500) galat
             from jsonb_array_elements(p_hasil) x),
  u as (update sipintas.kp_email_antrean a set
          status = case when h.ok then 'terkirim' when a.percobaan >= 3 then 'gagal' else 'antre' end,
          galat = case when h.ok then null else coalesce(h.galat, 'Gagal dikirim') end,
          dikirim_at = case when h.ok then now() else a.dikirim_at end
        from h where a.id = h.id and a.status = 'proses' returning h.ok)
  select count(*) filter (where ok), count(*) filter (where not ok) into v_ok, v_gagal from u;
  update private.kp_email_gerbang set kontak_at = now(), kuota_sisa = coalesce(p_kuota, kuota_sisa),
         galat_terakhir = case when p_galat is not null
                               then left(p_galat, 500) || ' (' || to_char(now() at time zone 'Asia/Jakarta', 'DD-MM HH24:MI') || ')'
                               else galat_terakhir end
  where id = 1;
  return jsonb_build_object('terkirim', v_ok, 'gagal', v_gagal);
end $$;

-- ---------------------------------------------------------------- 5. rekap: tanggal penilaian = tanggal dosen pembimbing
create or replace function sipintas.kp_rekap(p_periode_id uuid)
returns table (kelompok_id uuid, kelompok_no smallint, instansi text, pembimbing_kode text, pembimbing_nama text,
               judul_realisasi text, tanggal_mulai date, tanggal_selesai date, tanggal_penilaian date,
               mahasiswa_id uuid, nim text, nama text, status text, keterangan text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.kp_pantau() as boleh),
  kom as (
    select k.id, k.kode, k.bobot,
           (select sum(b.bobot) from sipintas.kp_butir b where b.komponen_id = k.id) as sb,
           (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id)::int as nb
    from sipintas.kp_komponen k, ok where k.periode_id = p_periode_id and ok.boleh),
  kel as (
    select kl.id, kl.no, kl.instansi, kl.pembimbing_id, kl.judul_realisasi, kl.judul_usulan, kl.tanggal_mulai, kl.tanggal_selesai
    from sipintas.kp_kelompok kl, ok where kl.periode_id = p_periode_id and ok.boleh),
  ang as (
    select a.kelompok_id, a.mahasiswa_id, a.status, a.keterangan
    from sipintas.kp_anggota a where a.periode_id = p_periode_id and a.kelompok_id in (select id from kel)),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci, p.tanggal
    from sipintas.kp_penilaian p where p.kelompok_id in (select id from kel)),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.kp_nilai n join sipintas.kp_butir b on b.id = n.butir_id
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
    from per group by per.kelompok_id, per.mahasiswa_id)
  select kel.id, kel.no, kel.instansi, d.kode_dosen, coalesce(d.nama_gelar, od.nama),
         coalesce(kel.judul_realisasi, kel.judul_usulan), kel.tanggal_mulai, kel.tanggal_selesai,
         (select p.tanggal from pen p join kom on kom.id = p.komponen_id where p.kelompok_id = kel.id and kom.kode = 'pembimbing'),
         ang.mahasiswa_id, m.nim, o.nama, ang.status, ang.keterangan,
         agg.komponen, agg.lengkap and ang.status = 'aktif', agg.semua_final,
         case when agg.lengkap and ang.status = 'aktif' then round(agg.total, 2) end,
         case when agg.lengkap and ang.status = 'aktif' then sipintas.huruf(agg.total, 'kp') end
  from ang join kel on kel.id = ang.kelompok_id
  join agg on agg.kelompok_id = ang.kelompok_id and agg.mahasiswa_id = ang.mahasiswa_id
  join core.orang o on o.id = ang.mahasiswa_id join core.mahasiswa m on m.orang_id = ang.mahasiswa_id
  left join core.dosen d on d.orang_id = kel.pembimbing_id left join core.orang od on od.id = kel.pembimbing_id
  order by kel.no, o.nama
$$;

-- ---------------------------------------------------------------- 6. grant
revoke execute on function private.kp_email_data(uuid), private.kp_email_antrekan(uuid, boolean), private.kp_email_trg(),
  private.kp_email_cek_alamat(text), private.kp_email_cek_token(text) from public, anon, authenticated;
revoke execute on function sipintas.kp_email_admin(int), sipintas.kp_email_atur(jsonb), sipintas.kp_email_kirim_ulang(bigint),
  sipintas.kp_email_batal(bigint), sipintas.kp_email_buat_token(), sipintas.kp_email_status_penilaian(uuid) from public, anon;
grant execute on function sipintas.kp_email_admin(int), sipintas.kp_email_atur(jsonb), sipintas.kp_email_kirim_ulang(bigint),
  sipintas.kp_email_batal(bigint), sipintas.kp_email_buat_token(), sipintas.kp_email_status_penilaian(uuid) to authenticated;
revoke execute on function gerbang.kp_email_ambil(text, int, int, text), gerbang.kp_email_lapor(text, jsonb, int, text) from public;
grant execute on function gerbang.kp_email_ambil(text, int, int, text), gerbang.kp_email_lapor(text, jsonb, int, text)
  to anon, authenticated, service_role;
revoke execute on function sipintas.kp_rekap(uuid) from public, anon;
grant execute on function sipintas.kp_rekap(uuid) to authenticated;
