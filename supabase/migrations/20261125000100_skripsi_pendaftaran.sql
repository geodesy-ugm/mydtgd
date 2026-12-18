-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS · Pendaftaran seminar & jadwal massal (25 Nov 2026)
--
-- 1) Draf nilai = cache otomatis. kirim_nilai(final=false) kini menerima isian sebagian
--    (butir kosong boleh); nilai draf baru dihitung bila semua butir terisi. Tombol "Simpan
--    draf" dihapus untuk dosen; isian tersimpan otomatis dan pulih saat halaman dibuka lagi
--    (juga oleh admin). Mengunci tetap hanya lewat "Kirim & kunci".
-- 2) Kotak masuk pendaftaran seminar (sipintas.pendaftaran) dari Google Form:
--    - otomatis: Apps Script onFormSubmit → gerbang.ta_pendaftaran (token per jenis), atau
--    - unggah CSV (unduhan Google Sheets / tempel / template sederhana) → ta_impor_pendaftaran.
--    Satu respons form = satu baris (kunci: jenis+tahap+NIM+waktu respons), jadi respons yang
--    sama tidak pernah masuk dua kali. Admin memproses (ta_proses_pendaftaran):
--      proposal → buat skripsi (status seminar_proposal) atau naikkan dari "bimbingan";
--      akhir    → perbarui skripsi yang SAMA menjadi seminar_akhir (judul, naskah, pendamping).
--    Berkas tetap di Drive; database hanya menyimpan tautannya.
-- 3) jadwal_batch: jadwal + penguji banyak mahasiswa sekaligus (seminar proposal per sesi).
-- Jalankan SETELAH 20261124001000_kk_kelola_anggota_luas.sql. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. kirim_nilai: draf sebagian
create or replace function sipintas.kirim_nilai(
  p_ujian_id uuid, p_skor jsonb, p_final boolean default true, p_peran text default null, p_catatan jsonb default null)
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
  v_rek     text;
  v_n_butir int; v_n_isi int;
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
  if p_final then
    -- kirim final: semua butir wajib, 0–100
    select string_agg(coalesce(r.no::text, s.key), ', ' order by coalesce(r.no, 999), s.key) into v_salah
    from (select key, value from jsonb_each(p_skor)) s
    full join (select no from sipintas.rubrik where jenis = v_u.jenis and tahap = v_u.tahap and aktif) r
      on s.key = r.no::text
    where r.no is null or s.key is null
       or case when jsonb_typeof(s.value) = 'number' then (s.value)::numeric not between 0 and 100 else true end;
    if v_salah is not null then
      raise exception 'Skor belum lengkap atau di luar rentang 0–100 pada butir: %', v_salah using errcode = '22023';
    end if;
  else
    -- draf (simpan otomatis): butir boleh kosong/null; yang terisi harus butir yang dikenal dan 0–100
    select string_agg(s.key, ', ' order by s.key) into v_salah
    from jsonb_each(p_skor) s
    left join sipintas.rubrik r on r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif and r.no::text = s.key
    where jsonb_typeof(s.value) <> 'null'
      and (r.no is null or jsonb_typeof(s.value) <> 'number' or (s.value)::numeric not between 0 and 100);
    if v_salah is not null then
      raise exception 'Skor di luar rentang 0–100 pada butir: %', v_salah using errcode = '22023';
    end if;
  end if;

  if p_catatan is not null and jsonb_typeof(p_catatan) <> 'object' then
    raise exception 'Format catatan tidak valid.' using errcode = '22023';
  end if;
  v_rek := nullif(btrim(p_catatan ->> 'rekomendasi_hasil'), '');
  if v_rek is not null and not exists (select 1 from sipintas.opsi_hasil o
                                       where o.jenis = v_u.jenis and o.tahap = v_u.tahap and o.kode = v_rek) then
    raise exception 'Rekomendasi hasil "%" tidak berlaku untuk tahap ini.', v_rek using errcode = '22023';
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
  from sipintas.rubrik r where r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif
    and jsonb_typeof(p_skor -> r.no::text) = 'number';

  select count(*) into v_n_butir from sipintas.rubrik r where r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif;
  select count(*) into v_n_isi from sipintas.penilaian_item i where i.penilaian_id = v_id and i.skor is not null;
  v_nilai := case when v_n_isi = v_n_butir and v_n_butir > 0 then private.hitung_penilaian(v_id) end;   -- draf sebagian: belum ada nilai
  update sipintas.penilaian
     set nilai = v_nilai, dikunci = p_final, diisi_oleh = v_saya,
         sumber = case when p_peran is null then 'sipintas' else 'admin' end,
         dikirim_at = case when p_final then now() else dikirim_at end,
         komentar          = case when p_catatan ? 'komentar'          then nullif(btrim(p_catatan ->> 'komentar'), '')          else komentar end,
         saran             = case when p_catatan ? 'saran'             then nullif(btrim(p_catatan ->> 'saran'), '')             else saran end,
         alasan_penolakan  = case when p_catatan ? 'alasan_penolakan'  then nullif(btrim(p_catatan ->> 'alasan_penolakan'), '')  else alasan_penolakan end,
         rekomendasi_hasil = case when p_catatan ? 'rekomendasi_hasil' then v_rek else rekomendasi_hasil end
   where id = v_id;

  return jsonb_build_object('penilaian_id', v_id, 'peran', v_peran, 'nilai', v_nilai, 'final', p_final,
                            'butir_terisi', v_n_isi, 'butir_total', v_n_butir, 'disimpan_at', now());
end $$;

-- ---------------------------------------------------------------- 2. pembantu: NIM & nama dosen
create or replace function private.nim_baku(p text)
returns text language sql immutable set search_path = '' as $$
  select case when x ~ '^\d{2}/?\d{6}/?[A-Z]{2,4}/?\d{5}$'
              then regexp_replace(x, '^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', '\1/\2/\3/\4') end
  from (select upper(regexp_replace(coalesce(p, ''), '\s', '', 'g')) as x) s
$$;

-- token nama untuk pencocokan: tanpa gelar (bagian setelah koma pertama dibuang), huruf kecil, tanpa tanda baca
create or replace function private.token_nama(p text)
returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(w order by w), '{}') from (
    select distinct w from regexp_split_to_table(
      regexp_replace(lower(translate(split_part(coalesce(p, ''), ',', 1), '''’`‘', '')), '[^a-z]+', ' ', 'g'), ' ') w
    where length(w) > 1 and w not in ('prof','dr','ir','eng','st','mt','msc','sc','phd','ipu','ipm','asean','apec','drs','hj','me','mg')
  ) x
$$;

-- Dosen dari teks bebas form ("Cecep Pratama", "Ir. I Made Andi Arsana, S.T., ME., Ph.D", "HST", email). null = tak yakin.
create or replace function private.dosen_dari_teks(p text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare t text := btrim(coalesce(p, '')); v_tok text[]; v uuid; n int;
begin
  if t = '' then return null; end if;
  if t ~ '^[A-Za-z]{3}$' then
    return (select d.orang_id from core.dosen d where d.kode_dosen = upper(t));
  end if;
  if t ~ '^[^@\s]+@[^@\s]+$' then
    return (select d.orang_id from core.dosen d join core.orang o on o.id = d.orang_id where o.email = lower(t));
  end if;
  v_tok := private.token_nama(t);
  if cardinality(v_tok) = 0 then return null; end if;
  -- semua kata nama dosen ada di teks; bila lebih dari satu, ambil yang paling banyak katanya (harus tunggal)
  select x.id, count(*) over () into v, n from (
    select d.orang_id as id, cardinality(private.token_nama(o.nama)) as k,
           max(cardinality(private.token_nama(o.nama))) over () as kmax
    from core.dosen d join core.orang o on o.id = d.orang_id
    where cardinality(private.token_nama(o.nama)) > 0 and private.token_nama(o.nama) <@ v_tok) x
  where x.k = x.kmax limit 1;
  if n = 1 then return v; end if;
  if n is null and cardinality(v_tok) = 1 then        -- satu kata ("Waljiyanto", "Bilal")
    select x.id, count(*) over () into v, n from (
      select d.orang_id as id from core.dosen d join core.orang o on o.id = d.orang_id
      where v_tok[1] = any (private.token_nama(o.nama))) x limit 1;
    if n = 1 then return v; end if;
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------- 3. kotak masuk pendaftaran
create table if not exists sipintas.pendaftaran (
  id              uuid primary key default gen_random_uuid(),
  jenis           text not null check (jenis in ('skripsi','tesis','disertasi')),
  tahap           text not null check (tahap in ('proposal','akhir')),
  waktu           timestamptz not null,                     -- timestamp respons Google Form (detik)
  nim_asli        text not null check (length(nim_asli) between 1 and 60),
  kunci_nim       text generated always as (upper(regexp_replace(nim_asli, '\s', '', 'g'))) stored,
  nim             text,                                      -- NIM baku (null bila tidak lengkap, mis. hanya NIU)
  nama            text check (length(nama) <= 200),
  email           text check (length(email) <= 200),
  judul           text check (length(judul) <= 1000),
  judul_en        text check (length(judul_en) <= 1000),
  pembimbing_teks  text check (length(pembimbing_teks) <= 300),
  pembimbing2_teks text check (length(pembimbing2_teks) <= 300),
  pembimbing_id   uuid references core.orang(id),
  pembimbing2_id  uuid references core.orang(id),
  link_berkas     text check (link_berkas ~ '^https://' and length(link_berkas) <= 500),
  link_berkas2    text check (link_berkas2 ~ '^https://' and length(link_berkas2) <= 500),
  keterangan      text check (length(keterangan) <= 2000),
  sumber          text not null default 'csv' check (sumber in ('webhook','csv')),
  status          text not null default 'baru' check (status in ('baru','diproses','diabaikan')),
  tugas_akhir_id  uuid references sipintas.tugas_akhir(id) on delete set null,
  hasil           text check (length(hasil) <= 1000),
  diproses_at     timestamptz,
  diproses_oleh   text,
  created_at      timestamptz not null default now(),
  unique (jenis, tahap, kunci_nim, waktu)
);
comment on table sipintas.pendaftaran is 'Kotak masuk respons Google Form pendaftaran seminar (proposal/akhir). Satu baris per respons; diproses admin menjadi data tugas akhir. Berkas tetap di Drive (hanya tautan).';
create index if not exists pendaftaran_status_idx on sipintas.pendaftaran (jenis, tahap, status, waktu desc);
create index if not exists pendaftaran_nim_idx on sipintas.pendaftaran (jenis, kunci_nim);

drop trigger if exists trg_audit on sipintas.pendaftaran;
create trigger trg_audit after insert or update or delete on sipintas.pendaftaran for each row execute function private.catat_audit('id');

create table if not exists private.ta_token_gform (
  jenis        text primary key check (jenis in ('skripsi','tesis','disertasi')),
  token_hash   text not null,
  dibuat_at    timestamptz not null default now(),
  dibuat_oleh  text,
  terakhir_at  timestamptz
);
alter table private.ta_token_gform enable row level security;   -- tanpa policy: hanya fungsi definer

-- Simpan satu respons (dipakai webhook & impor CSV). Hasil: baru | ganda | galat (+pesan)
create or replace function private.ta_simpan_pendaftaran(p_jenis text, p_tahap text, x jsonb, p_sumber text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_waktu timestamptz; v_nim text; v_id uuid; v_link text; v_link2 text;
  v_pb text := nullif(left(btrim(coalesce(x ->> 'pembimbing', '')), 300), '');
  v_pb2 text := nullif(left(btrim(coalesce(x ->> 'pembimbing2', '')), 300), '');
begin
  if p_tahap not in ('proposal','akhir') then return jsonb_build_object('status', 'galat', 'pesan', 'Tahap tidak dikenal.'); end if;
  begin
    v_waktu := date_trunc('second', (x ->> 'waktu')::timestamptz);
  exception when others then v_waktu := null;
  end;
  if v_waktu is null or v_waktu < timestamptz '2010-01-01' or v_waktu > now() + interval '1 day' then
    return jsonb_build_object('status', 'galat', 'pesan', format('Timestamp "%s" tidak terbaca.', left(coalesce(x ->> 'waktu', ''), 40)));
  end if;
  v_nim := left(btrim(coalesce(x ->> 'nim', '')), 60);
  if v_nim = '' or v_nim = '-' then return jsonb_build_object('status', 'galat', 'pesan', 'NIM kosong.'); end if;
  v_link := nullif(btrim(coalesce(x ->> 'link_berkas', '')), '');
  if v_link !~ '^https://' or length(v_link) > 500 then v_link := null; end if;
  v_link2 := nullif(btrim(coalesce(x ->> 'link_berkas2', '')), '');
  if v_link2 !~ '^https://' or length(v_link2) > 500 then v_link2 := null; end if;

  insert into sipintas.pendaftaran (jenis, tahap, waktu, nim_asli, nim, nama, email, judul, judul_en,
      pembimbing_teks, pembimbing2_teks, pembimbing_id, pembimbing2_id, link_berkas, link_berkas2, keterangan, sumber)
  values (p_jenis, p_tahap, v_waktu, v_nim, private.nim_baku(v_nim),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'nama', ''), '\s+', ' ', 'g')), 200), ''),
      nullif(lower(left(btrim(coalesce(x ->> 'email', '')), 200)), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul', ''), '\s+', ' ', 'g')), 1000), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul_en', ''), '\s+', ' ', 'g')), 1000), ''),
      v_pb, v_pb2, private.dosen_dari_teks(v_pb), private.dosen_dari_teks(v_pb2), v_link, v_link2,
      nullif(left(btrim(coalesce(x ->> 'keterangan', '')), 2000), ''), p_sumber)
  on conflict (jenis, tahap, kunci_nim, waktu) do nothing
  returning id into v_id;
  return jsonb_build_object('status', case when v_id is null then 'ganda' else 'baru' end, 'id', v_id);
end $$;

-- Token webhook per jenis (admin jenis). Token polos hanya ditampilkan sekali.
create or replace function sipintas.ta_buat_token_gform(p_jenis text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.admin_sipintas(p_jenis) then raise exception 'Hanya admin SIPINTAS %.', p_jenis using errcode = '42501'; end if;
  v_token := 'ta_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into private.ta_token_gform (jenis, token_hash, dibuat_at, dibuat_oleh)
  values (p_jenis, encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), now(), private.email_saya())
  on conflict (jenis) do update set token_hash = excluded.token_hash, dibuat_at = excluded.dibuat_at,
    dibuat_oleh = excluded.dibuat_oleh, terakhir_at = null;
  return v_token;
end $$;

create or replace function sipintas.ta_status_token_gform(p_jenis text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.admin_sipintas(p_jenis) then
    coalesce((select jsonb_build_object('ada', true, 'dibuat_at', t.dibuat_at, 'dibuat_oleh', t.dibuat_oleh, 'terakhir_at', t.terakhir_at)
              from private.ta_token_gform t where t.jenis = p_jenis), jsonb_build_object('ada', false)) end
$$;

-- Webhook Apps Script (anon, bertoken). p_respon = { waktu, nim, nama, email, judul, judul_en, pembimbing,
-- pembimbing2, link_berkas, link_berkas2, keterangan }. Token hanya bisa MENAMBAH respons ke kotak masuk.
create schema if not exists gerbang;
grant usage on schema gerbang to anon, authenticated, service_role;

create or replace function gerbang.ta_pendaftaran(p_token text, p_jenis text, p_tahap text, p_respon jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_hash text; h jsonb;
begin
  select t.token_hash into v_hash from private.ta_token_gform t where t.jenis = p_jenis;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
  if p_respon is null or jsonb_typeof(p_respon) <> 'object' or length(p_respon::text) > 20000 then
    raise exception 'Data respons tidak valid.' using errcode = '22023';
  end if;
  h := private.ta_simpan_pendaftaran(p_jenis, p_tahap, p_respon, 'webhook');
  if h ->> 'status' = 'galat' then raise exception '%', h ->> 'pesan' using errcode = '22023'; end if;
  update private.ta_token_gform set terakhir_at = now() where jenis = p_jenis;
  return jsonb_build_object('status', h ->> 'status');
end $$;

-- Impor CSV oleh admin (unduhan Google Sheets / tempel / template). Baris lama dipilah di browser (filter "sejak").
create or replace function sipintas.ta_impor_pendaftaran(p_jenis text, p_tahap text, p_baris jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x jsonb; i int := 0; h jsonb; n_baru int := 0; n_ganda int := 0; v_galat jsonb := '[]';
begin
  if not private.admin_sipintas(p_jenis) then raise exception 'Hanya admin SIPINTAS %.', p_jenis using errcode = '42501'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' then raise exception 'Tidak ada baris data.' using errcode = '22023'; end if;
  if jsonb_array_length(p_baris) > 3000 then raise exception 'Maksimal 3000 baris per unggahan.' using errcode = '22023'; end if;
  for x in select * from jsonb_array_elements(p_baris) loop
    i := i + 1;
    h := private.ta_simpan_pendaftaran(p_jenis, p_tahap, x, 'csv');
    if h ->> 'status' = 'baru' then n_baru := n_baru + 1;
    elsif h ->> 'status' = 'ganda' then n_ganda := n_ganda + 1;
    else v_galat := v_galat || jsonb_build_object('baris', coalesce((x ->> 'baris')::int, i), 'pesan', h ->> 'pesan');
    end if;
  end loop;
  return jsonb_build_object('baru', n_baru, 'ganda', n_ganda, 'galat', v_galat);
end $$;

-- Daftar kotak masuk + keadaan di SIPINTAS (security_invoker: RLS pendaftaran & tugas_akhir berlaku)
create or replace view sipintas.v_pendaftaran with (security_invoker = true) as
select p.id, p.jenis, p.tahap, p.waktu, p.nim_asli, p.nim, p.nama, p.email, p.judul, p.judul_en,
       p.pembimbing_teks, p.pembimbing2_teks, p.pembimbing_id, p.pembimbing2_id,
       coalesce(d1.nama_gelar, o1.nama) as pembimbing_nama, d1.kode_dosen as pembimbing_kode,
       coalesce(d2.nama_gelar, o2.nama) as pembimbing2_nama, d2.kode_dosen as pembimbing2_kode,
       p.link_berkas, p.link_berkas2, p.keterangan, p.sumber, p.status, p.hasil, p.diproses_at, p.diproses_oleh,
       p.created_at, p.kunci_nim,
       m.orang_id as mahasiswa_id, m.nim as nim_terdaftar, om.nama as nama_terdaftar,
       t.id as ta_id, t.status as ta_status, t.judul_proposal as ta_judul_proposal, t.judul_akhir as ta_judul_akhir,
       tpb.orang_id as ta_pembimbing_id, coalesce(tpd.nama_gelar, tpo.nama) as ta_pembimbing,
       (select count(*) from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = p.tahap and u.status <> 'dibatalkan') as ta_ujian_tahap,
       (select count(*) from sipintas.pendaftaran q where q.jenis = p.jenis and q.tahap = p.tahap and q.kunci_nim = p.kunci_nim) as jumlah_daftar,
       coalesce(p.tugas_akhir_id, t.id) as tugas_akhir_id
from sipintas.pendaftaran p
left join core.mahasiswa m on m.nim = p.nim
  or (p.nim is null and p.kunci_nim ~ '^\d{6}$' and m.niu = p.kunci_nim)
left join core.orang om on om.id = m.orang_id
left join sipintas.tugas_akhir t on t.mahasiswa_id = m.orang_id and t.jenis = p.jenis
left join sipintas.pembimbing tpb on tpb.tugas_akhir_id = t.id and tpb.urutan = 1
left join core.orang tpo on tpo.id = tpb.orang_id
left join core.dosen tpd on tpd.orang_id = tpb.orang_id
left join core.orang o1 on o1.id = p.pembimbing_id
left join core.dosen d1 on d1.orang_id = p.pembimbing_id
left join core.orang o2 on o2.id = p.pembimbing2_id
left join core.dosen d2 on d2.orang_id = p.pembimbing2_id;

-- Proses pendaftaran terpilih → data tugas akhir. p_ubah = { "<id>": { "nim": "...", "nama": "...",
-- "pembimbing_id": "...", "pembimbing2_id": "...", "judul": "..." } } (koreksi admin dari layar).
-- Per baris: galat tidak membatalkan baris lain (savepoint). Hasil: [{id, nim, nama, aksi, pesan, ta}]
create or replace function sipintas.ta_proses_pendaftaran(p_ids uuid[], p_ubah jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r record; c jsonb; v_hasil jsonb := '[]';
  v_nim text; v_nama text; v_email text; v_judul text; v_pb uuid; v_pb2 uuid;
  v_mhs uuid; v_ta record; v_ta_id uuid; v_aksi text; v_pesan text; v_warn text[];
  v_jenjang text; v_last record; v_tpb uuid; v_email_ada uuid;
begin
  if p_ids is null or cardinality(p_ids) = 0 then raise exception 'Pilih pendaftaran yang akan diproses.' using errcode = '22023'; end if;
  if cardinality(p_ids) > 500 then raise exception 'Maksimal 500 pendaftaran sekali proses.' using errcode = '22023'; end if;
  if exists (select 1 from sipintas.pendaftaran p where p.id = any (p_ids) and not private.admin_sipintas(p.jenis)) then
    raise exception 'Hanya admin SIPINTAS jenis tersebut.' using errcode = '42501';
  end if;

  -- per NIM hanya respons TERBARU yang diproses; respons lama (terpilih maupun tidak) ditandai digantikan
  for r in
    select distinct on (p.jenis, p.tahap, p.kunci_nim) p.*
    from sipintas.pendaftaran p
    where p.id = any (p_ids) and p.status = 'baru'
    order by p.jenis, p.tahap, p.kunci_nim, p.waktu desc
  loop
    c := coalesce(p_ubah -> r.id::text, '{}');
    v_warn := '{}'; v_ta_id := null;
    v_jenjang := case r.jenis when 'skripsi' then 'S1' when 'tesis' then 'S2' else 'S3' end;
    begin
      v_nim := coalesce(private.nim_baku(c ->> 'nim'), r.nim);
      v_nama := coalesce(nullif(btrim(c ->> 'nama'), ''), r.nama);
      v_email := r.email;
      v_judul := coalesce(nullif(btrim(c ->> 'judul'), ''), r.judul);
      v_pb := coalesce(nullif(c ->> 'pembimbing_id', '')::uuid, r.pembimbing_id);
      v_pb2 := coalesce(nullif(c ->> 'pembimbing2_id', '')::uuid, r.pembimbing2_id);
      if v_pb is not null and not exists (select 1 from core.dosen d where d.orang_id = v_pb)
         and not (r.jenis = 'disertasi' and exists (select 1 from core.tamu g where g.orang_id = v_pb)) then
        raise exception 'Pembimbing yang dipilih bukan dosen terdaftar.';
      end if;
      if v_pb2 = v_pb then v_pb2 := null; end if;

      -- mahasiswa: NIM lengkap, atau cocok NIU dengan mahasiswa terdaftar
      v_mhs := null;
      if v_nim is not null then
        select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
      elsif r.kunci_nim ~ '^\d{6}$' then
        select m.orang_id, m.nim into v_mhs, v_nim from core.mahasiswa m where m.niu = r.kunci_nim limit 1;
      end if;
      if v_nim is null then
        raise exception 'NIM "%" tidak lengkap. Isi NIM lengkap (mis. 22/493187/TK/54013) lalu proses lagi.', r.nim_asli;
      end if;
      if v_mhs is null then
        if v_nama is null then raise exception 'Nama mahasiswa kosong.'; end if;
        if exists (select 1 from core.mahasiswa m where m.niu = split_part(v_nim, '/', 2)) then
          raise exception 'NIM % mirip NIM terdaftar (NIU sama) — periksa salah ketik.', v_nim;
        end if;
        if v_email is not null then
          select o.id into v_email_ada from core.orang o where o.email = v_email;
          if v_email_ada is not null then v_email := null; v_warn := v_warn || text 'email form sudah dipakai akun lain, tidak disimpan'; end if;
        end if;
        insert into core.orang (email, nama) values (v_email, v_nama) returning id into v_mhs;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, v_jenjang);
        v_warn := v_warn || text 'mahasiswa baru ditambahkan ke MyDTGD';
      end if;

      select t.* into v_ta from sipintas.tugas_akhir t where t.mahasiswa_id = v_mhs and t.jenis = r.jenis;
      select pb.orang_id into v_tpb from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta.id and pb.urutan = 1;

      if r.tahap = 'proposal' then
        select u.* into v_last from sipintas.ujian u where u.tugas_akhir_id = v_ta.id and u.tahap = 'proposal'
          and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
        if v_ta.id is null then
          if v_pb is null then raise exception 'Pembimbing "%" belum dikenali — pilih pembimbing lalu proses lagi.', coalesce(r.pembimbing_teks, '-'); end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, link_proposal, tanggal_mulai)
          values (r.jenis, v_mhs, 'seminar_proposal', v_judul, r.link_berkas, r.waktu::date)
          returning id into v_ta_id;
          insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          if v_pb2 is not null then insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2); end if;
          v_aksi := 'dibuat'; v_pesan := 'Data baru, menunggu jadwal seminar proposal';
        elsif v_ta.status = 'bimbingan' or (v_ta.status = 'seminar_proposal' and v_last.id is null)
              or (v_ta.status in ('seminar_proposal','revisi_proposal') and v_last.hasil = 'tidak_diterima') then
          v_ta_id := v_ta.id;
          update sipintas.tugas_akhir set status = 'seminar_proposal',
                 judul_proposal = coalesce(v_judul, judul_proposal), link_proposal = coalesce(r.link_berkas, link_proposal)
           where id = v_ta_id;
          if v_tpb is null and v_pb is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          elsif v_pb is not null and v_tpb <> v_pb then
            v_warn := v_warn || text 'pembimbing di form berbeda dengan data SIPINTAS (data SIPINTAS dipertahankan)';
          end if;
          v_aksi := 'diperbarui';
          v_pesan := case when v_last.hasil = 'tidak_diterima' then 'Daftar ulang seminar proposal (percobaan berikutnya)'
                          when v_ta.status = 'bimbingan' then 'Status bimbingan → seminar proposal'
                          else 'Judul/berkas proposal diperbarui' end;
        else
          v_ta_id := v_ta.id; v_aksi := 'sudah';
          v_pesan := format('Sudah tercatat (status %s) — tidak diubah', v_ta.status);
        end if;

      else  -- tahap akhir: memperbarui skripsi yang sama
        select u.* into v_last from sipintas.ujian u where u.tugas_akhir_id = v_ta.id and u.tahap = 'akhir'
          and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
        if v_ta.id is null then
          if v_pb is null then raise exception 'Pembimbing "%" belum dikenali — pilih pembimbing lalu proses lagi.', coalesce(r.pembimbing_teks, '-'); end if;
          insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_akhir, link_naskah, tanggal_mulai, catatan_admin)
          values (r.jenis, v_mhs, 'seminar_akhir', v_judul, r.link_berkas, r.waktu::date,
                  'Dibuat dari pendaftaran seminar akhir; data seminar proposal tidak ada di SIPINTAS.')
          returning id into v_ta_id;
          insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          if v_pb2 is not null then insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2); end if;
          v_aksi := 'dibuat'; v_pesan := 'Data baru tanpa riwayat proposal, menunggu jadwal seminar akhir';
          v_warn := v_warn || text 'seminar proposal tidak tercatat di SIPINTAS';
        elsif v_ta.status in ('bimbingan','seminar_proposal','revisi_proposal')
              or (v_ta.status = 'seminar_akhir' and (v_last.id is null or v_last.status = 'dijadwalkan'))
              or (v_ta.status in ('seminar_akhir','revisi_akhir') and v_last.hasil in ('ujian_ulang','tidak_lulus')) then
          v_ta_id := v_ta.id;
          if v_ta.status in ('bimbingan','seminar_proposal') then
            v_warn := v_warn || text 'seminar proposal belum tercatat selesai';
          end if;
          update sipintas.tugas_akhir set status = 'seminar_akhir',
                 judul_akhir = coalesce(v_judul, judul_akhir), link_naskah = coalesce(r.link_berkas, link_naskah)
           where id = v_ta_id;
          if v_tpb is null and v_pb is not null then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 1, v_pb);
          elsif v_pb is not null and v_tpb <> v_pb then
            v_warn := v_warn || text 'pembimbing utama di form berbeda dengan data SIPINTAS (data SIPINTAS dipertahankan)';
          end if;
          if v_pb2 is not null and v_pb2 is distinct from coalesce(v_tpb, v_pb)
             and not exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta_id and pb.urutan = 2) then
            insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_ta_id, 2, v_pb2);
            v_warn := v_warn || text 'pembimbing pendamping ditambahkan';
          end if;
          v_aksi := 'diperbarui';
          v_pesan := case when v_last.hasil in ('ujian_ulang','tidak_lulus') then 'Daftar ulang seminar akhir (percobaan berikutnya)'
                          else format('Status %s → seminar akhir; judul & naskah diperbarui', v_ta.status) end;
        else
          v_ta_id := v_ta.id; v_aksi := 'sudah';
          v_pesan := format('Sudah tercatat (status %s) — tidak diubah', v_ta.status);
        end if;
      end if;

      update sipintas.pendaftaran set status = 'diproses', tugas_akhir_id = v_ta_id, nim = v_nim,
             pembimbing_id = coalesce(v_pb, pembimbing_id), pembimbing2_id = coalesce(v_pb2, pembimbing2_id),
             hasil = left(v_pesan || case when cardinality(v_warn) > 0 then ' · ' || array_to_string(v_warn, '; ') else '' end, 1000),
             diproses_at = now(), diproses_oleh = private.email_saya()
       where id = r.id;
      update sipintas.pendaftaran set status = 'diabaikan', tugas_akhir_id = v_ta_id,
             hasil = 'Digantikan pendaftaran yang lebih baru (' || to_char(r.waktu at time zone 'Asia/Jakarta', 'DD/MM/YYYY HH24:MI') || ')',
             diproses_at = now(), diproses_oleh = private.email_saya()
       where jenis = r.jenis and tahap = r.tahap and kunci_nim = r.kunci_nim and status = 'baru' and id <> r.id and waktu < r.waktu;
      v_hasil := v_hasil || jsonb_build_object('id', r.id, 'nim', v_nim, 'nama', coalesce(v_nama, r.nim_asli), 'aksi', v_aksi,
                                               'pesan', v_pesan, 'catatan', to_jsonb(v_warn), 'ta', v_ta_id);
    exception when others then
      v_hasil := v_hasil || jsonb_build_object('id', r.id, 'nim', coalesce(r.nim, r.nim_asli), 'nama', r.nama, 'aksi', 'galat', 'pesan', sqlerrm);
    end;
  end loop;
  return v_hasil;
end $$;

-- Abaikan / kembalikan ke kotak masuk
create or replace function sipintas.ta_tandai_pendaftaran(p_ids uuid[], p_status text, p_alasan text default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_status not in ('baru','diabaikan') then raise exception 'Status tidak dikenal.' using errcode = '22023'; end if;
  if exists (select 1 from sipintas.pendaftaran p where p.id = any (p_ids) and not private.admin_sipintas(p.jenis)) then
    raise exception 'Hanya admin SIPINTAS jenis tersebut.' using errcode = '42501';
  end if;
  update sipintas.pendaftaran
     set status = p_status,
         hasil = case when p_status = 'baru' then null else left(coalesce(nullif(btrim(p_alasan), ''), 'Diabaikan admin'), 1000) end,
         diproses_at = case when p_status = 'baru' then null else now() end,
         diproses_oleh = case when p_status = 'baru' then null else private.email_saya() end,
         tugas_akhir_id = case when p_status = 'baru' then null else tugas_akhir_id end
   where id = any (p_ids) and status <> p_status and (p_status = 'diabaikan' or status = 'diabaikan');
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- 4. jadwal massal
-- p_baris = [{ tugas_akhir_id, tanggal: 'YYYY-MM-DD', jam_mulai: 'HH:MM', jam_selesai, ruang,
--              penguji: { "penguji1": "<orang_id>", "penguji2": "<orang_id>" } }, …]
-- Peran yang diisi otomatis dari pembimbing (mis. Ketua Sidang skripsi) tidak perlu dikirim.
-- p_simpan=false → hanya periksa. Semua atau tidak sama sekali.
create or replace function sipintas.jadwal_batch(p_jenis text, p_tahap text, p_baris jsonb, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  x jsonb; i int := 0; v_galat jsonb := '[]'; v_rencana jsonb := '[]'; r jsonb;
  v_ta record; v_u record; v_tgl date; v_mulai time; v_selesai time; v_ruang text;
  v_peran record; v_id uuid; v_pb uuid[]; v_ids uuid[]; v_aksi text; v_uid uuid; v_next smallint; k text; v_lbl text;
  n_baru int := 0; n_ubah int := 0;
begin
  if p_jenis not in ('skripsi','tesis') then raise exception 'Jadwal massal hanya untuk skripsi dan tesis.' using errcode = '22023'; end if;
  if p_tahap not in ('proposal','akhir') then raise exception 'Tahap tidak dikenal.' using errcode = '22023'; end if;
  if not private.admin_sipintas(p_jenis) then raise exception 'Hanya admin SIPINTAS %.', p_jenis using errcode = '42501'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'Pilih minimal satu mahasiswa.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 60 then raise exception 'Maksimal 60 mahasiswa sekali simpan.' using errcode = '22023'; end if;

  for x in select * from jsonb_array_elements(p_baris) loop
    i := i + 1;
    select t.id, t.status, o.nama, m.nim into v_ta
    from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id join core.orang o on o.id = t.mahasiswa_id
    where t.id = nullif(x ->> 'tugas_akhir_id', '')::uuid and t.jenis = p_jenis;
    if v_ta.id is null then
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', 'Data tugas akhir tidak ditemukan.'); continue;
    end if;
    begin v_tgl := (x ->> 'tanggal')::date; exception when others then v_tgl := null; end;
    begin v_mulai := nullif(x ->> 'jam_mulai', '')::time; v_selesai := nullif(x ->> 'jam_selesai', '')::time;
    exception when others then v_mulai := null; v_selesai := null; end;
    v_ruang := nullif(left(btrim(coalesce(x ->> 'ruang', '')), 120), '');
    if v_tgl is null then
      v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama, 'pesan', 'Tanggal wajib diisi.'); continue;
    end if;
    if v_mulai is not null and v_selesai is not null and v_selesai <= v_mulai then
      v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama, 'pesan', 'Jam selesai harus setelah jam mulai.'); continue;
    end if;

    -- ujian aktif tahap ini
    select u.id, u.status, u.dikunci, u.percobaan, u.hasil,
           exists (select 1 from sipintas.penilaian p where p.ujian_id = u.id) as ada_nilai into v_u
    from sipintas.ujian u where u.tugas_akhir_id = v_ta.id and u.tahap = p_tahap and u.status <> 'dibatalkan'
    order by u.percobaan desc limit 1;
    if v_u.id is null then v_aksi := 'baru';
    elsif v_u.status = 'dijadwalkan' and not v_u.dikunci then v_aksi := 'ubah';
    elsif v_ta.status = 'seminar_' || p_tahap then v_aksi := 'ulang';          -- sudah pernah, didaftarkan lagi (sidang ulang)
    else
      v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama,
        'pesan', format('%s sudah dilaksanakan (status %s). Untuk sidang ulang gunakan tombol di detail mahasiswa.',
                        case p_tahap when 'proposal' then 'Seminar proposal' else 'Seminar akhir' end, v_ta.status));
      continue;
    end if;

    -- penguji yang dipilih admin (peran tanpa slot pembimbing)
    select array_agg(pb.orang_id order by pb.urutan) into v_pb from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta.id;
    if not exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta.id and pb.urutan = 1) then
      v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama, 'pesan', 'Pembimbing utama belum diatur.'); continue;
    end if;
    v_ids := '{}';
    for v_peran in select pt.peran, pt.label, pt.dari_pembimbing, pt.wajib from sipintas.peran_tahap pt
                   where pt.jenis = p_jenis and pt.tahap = p_tahap order by pt.urutan loop
      if v_peran.dari_pembimbing is not null then
        v_ids := v_ids || (select pb.orang_id from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta.id and pb.urutan = v_peran.dari_pembimbing);
        continue;
      end if;
      v_id := nullif(x -> 'penguji' ->> v_peran.peran, '')::uuid;
      if v_id is null then
        if v_peran.wajib then
          v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama, 'pesan', v_peran.label || ' belum dipilih.');
          v_ids := null; exit;
        end if;
        continue;
      end if;
      if not exists (select 1 from core.dosen d join core.orang o on o.id = d.orang_id where d.orang_id = v_id and o.aktif)
         and not exists (select 1 from core.tamu g where g.orang_id = v_id) then
        v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama, 'pesan', v_peran.label || ' bukan dosen/penguji terdaftar.');
        v_ids := null; exit;
      end if;
      if v_id = any (v_ids) or v_id = any (v_pb) then
        v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama,
          'pesan', v_peran.label || ' tidak boleh sama dengan pembimbing atau penguji lain.');
        v_ids := null; exit;
      end if;
      if v_aksi = 'ubah' and exists (select 1 from sipintas.penilaian p join sipintas.penguji g on g.ujian_id = p.ujian_id and g.peran = p.peran
                                     where p.ujian_id = v_u.id and p.peran = v_peran.peran and g.orang_id <> v_id) then
        v_galat := v_galat || jsonb_build_object('baris', i, 'nama', v_ta.nama,
          'pesan', v_peran.label || ' sudah mulai menilai; tidak bisa diganti dari sini.');
        v_ids := null; exit;
      end if;
      v_ids := v_ids || v_id;
    end loop;
    if v_ids is null then continue; end if;

    v_rencana := v_rencana || jsonb_build_object('ta', v_ta.id, 'aksi', v_aksi, 'ujian', v_u.id, 'percobaan', v_u.percobaan,
      'tanggal', v_tgl, 'jam_mulai', v_mulai, 'jam_selesai', v_selesai, 'ruang', v_ruang, 'penguji', coalesce(x -> 'penguji', '{}'));
  end loop;

  select count(*) filter (where e ->> 'aksi' in ('baru','ulang')), count(*) filter (where e ->> 'aksi' = 'ubah')
    into n_baru, n_ubah from jsonb_array_elements(v_rencana) e;

  if p_simpan and jsonb_array_length(v_galat) = 0 then
    for r in select * from jsonb_array_elements(v_rencana) loop
      if r ->> 'aksi' = 'ubah' then
        v_uid := (r ->> 'ujian')::uuid;
        update sipintas.ujian set tanggal = (r ->> 'tanggal')::date, jam_mulai = (r ->> 'jam_mulai')::time,
               jam_selesai = (r ->> 'jam_selesai')::time, ruang = coalesce(r ->> 'ruang', ruang)
         where id = v_uid;
      else
        v_next := case when r ->> 'aksi' = 'ulang' then (r ->> 'percobaan')::smallint + 1 else 1 end;
        insert into sipintas.ujian (tugas_akhir_id, tahap, percobaan, tanggal, jam_mulai, jam_selesai, ruang)
        values ((r ->> 'ta')::uuid, p_tahap, v_next, (r ->> 'tanggal')::date, (r ->> 'jam_mulai')::time,
                (r ->> 'jam_selesai')::time, r ->> 'ruang')
        returning id into v_uid;                                   -- trigger: slot pembimbing terisi, status maju
      end if;
      -- penguji pilihan: hapus dulu yang berubah (hindari bentrok unik saat P1/P2 ditukar), lalu isi
      delete from sipintas.penguji g using jsonb_each_text(r -> 'penguji') s
       where g.ujian_id = v_uid and g.peran = s.key and g.orang_id <> s.value::uuid
         and not exists (select 1 from sipintas.penilaian p where p.ujian_id = v_uid and p.peran = g.peran);
      for k in select jsonb_object_keys(r -> 'penguji') loop
        insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_uid, k, (r -> 'penguji' ->> k)::uuid)
        on conflict (ujian_id, peran) do nothing;
      end loop;
    end loop;
  end if;

  return jsonb_build_object('galat', v_galat, 'baru', n_baru, 'ubah', n_ubah,
                            'disimpan', p_simpan and jsonb_array_length(v_galat) = 0);
end $$;

-- ---------------------------------------------------------------- 5. RLS & grant
alter table sipintas.pendaftaran enable row level security;
drop policy if exists pendaftaran_baca on sipintas.pendaftaran;
create policy pendaftaran_baca on sipintas.pendaftaran for select to authenticated
  using (jenis in (select unnest(private.jenis_pantau())));          -- admin & pemantau jenis; tulis hanya lewat RPC
grant select on sipintas.pendaftaran, sipintas.v_pendaftaran to authenticated;

revoke execute on function private.nim_baku(text), private.token_nama(text), private.dosen_dari_teks(text),
  private.ta_simpan_pendaftaran(text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function sipintas.ta_buat_token_gform(text), sipintas.ta_status_token_gform(text),
  sipintas.ta_impor_pendaftaran(text, text, jsonb), sipintas.ta_proses_pendaftaran(uuid[], jsonb),
  sipintas.ta_tandai_pendaftaran(uuid[], text, text), sipintas.jadwal_batch(text, text, jsonb, boolean) from public, anon;
grant execute on function sipintas.ta_buat_token_gform(text), sipintas.ta_status_token_gform(text),
  sipintas.ta_impor_pendaftaran(text, text, jsonb), sipintas.ta_proses_pendaftaran(uuid[], jsonb),
  sipintas.ta_tandai_pendaftaran(uuid[], text, text), sipintas.jadwal_batch(text, text, jsonb, boolean) to authenticated;
revoke execute on function gerbang.ta_pendaftaran(text, text, text, jsonb) from public;
grant execute on function gerbang.ta_pendaftaran(text, text, text, jsonb) to anon, authenticated;
