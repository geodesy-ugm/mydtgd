-- =====================================================================
-- MyDTGD v2.0 — Pesan Ruang: PESAN BANYAK RUANG SEKALIGUS + PERIODIK HARI KERJA (6 Des 2026)
-- Latar: UAS Gasal 2026/2027 (Senin–Jumat) memakai III.1–III.7. Sebelumnya harus memesan 7 kali, periodik ikut
-- memesan Sabtu/Minggu, dan layar TV menampilkan agenda yang sama 7 baris.
--   1. pesan(): p.ruang_list = ["III.1", …] (maks 20 ruang). Semua ruang diperiksa bentroknya lebih dulu; bila satu
--      saja bentrok, TIDAK ADA yang disimpan (atomik). Tiap ruang tetap satu baris/seri sendiri (penjaga bentrok
--      per ruang tidak berubah), diikat dengan kolom baru pesanan.grup_id. p.ruang (satu ruang) tetap didukung.
--   2. Periodik/berulang: p.hari_kerja = true → Sabtu & Minggu dilewati; p.lewati_tanggal = ["2026-12-25", …]
--      → tanggal libur nasional dilewati (daftar dikirim browser dari kalender libur). Hasil mengembalikan
--      `dilewati` agar pemesan tahu tanggal mana yang tidak dipesan.
--   3. Lingkup 'grup' untuk ubah() / hapus() / atur_peserta(): agenda ini & berikutnya di SEMUA ruang dalam grup.
--      Pada lingkup grup ruangan tidak dapat diganti (tiap baris tetap di ruangnya).
--   4. agenda() mengirim grup_id; rincian() mengirim info grup; email menyebut semua ruangan;
--      core.ringkasan_saya() menghitung agenda yang sama di beberapa ruang sebagai satu agenda.
-- Jalankan SETELAH 20261126000300_pesanruang_peserta.sql. Aman dijalankan ulang.
-- =====================================================================

alter table pesanruang.pesanan add column if not exists grup_id uuid;
create index if not exists pesanan_grup_idx on pesanruang.pesanan (grup_id, tanggal) where grup_id is not null;
comment on column pesanruang.pesanan.grup_id is 'Pesanan yang dibuat bersama untuk beberapa ruang sekaligus (mis. UAS di III.1–III.7).';

-- ---------------------------------------------------------------- helper: "III.1, III.2, …, III.7" → "III.1–III.7"
create or replace function private.pr_ringkas_ruang(p_ruang text[])
returns text language plpgsql immutable set search_path = '' as $$
declare
  v_out   text[] := '{}';
  v_pref  text; v_awal int; v_akhir int; v_awal_kode text; v_akhir_kode text;
  k text; m text[];
begin
  if p_ruang is null or cardinality(p_ruang) = 0 then return null; end if;
  foreach k in array p_ruang loop
    m := regexp_match(k, '^(.*?)(\d+)$');
    if m is not null and v_pref is not null and m[1] = v_pref and m[2]::int = v_akhir + 1 then
      v_akhir := m[2]::int; v_akhir_kode := k;
      continue;
    end if;
    if v_awal_kode is not null then
      v_out := v_out || case when v_akhir - v_awal >= 2 then v_awal_kode || '–' || v_akhir_kode
                             when v_akhir > v_awal then v_awal_kode || ', ' || v_akhir_kode else v_awal_kode end;
    end if;
    v_awal_kode := k; v_akhir_kode := k;
    if m is not null then v_pref := m[1]; v_awal := m[2]::int; v_akhir := v_awal;
    else v_pref := null; v_awal := 0; v_akhir := 0; end if;
  end loop;
  v_out := v_out || case when v_akhir - v_awal >= 2 then v_awal_kode || '–' || v_akhir_kode
                         when v_akhir > v_awal then v_awal_kode || ', ' || v_akhir_kode else v_awal_kode end;
  return array_to_string(v_out, ', ');
end $$;

-- ---------------------------------------------------------------- data email: semua ruang + jumlah tanggal (bukan baris)
create or replace function private.pr_data_email(p_ids bigint[], p_tambahan jsonb default '{}')
returns jsonb language sql stable security definer set search_path = '' as $$
  with x as (select p.* from pesanruang.pesanan p where p.id = any (p_ids)),
  a as (select * from x order by tanggal, mulai, ruang_kode limit 1),
  rr as (select r.kode, r.nama, r.urutan from pesanruang.ruang r where r.kode in (select ruang_kode from x))
  select jsonb_build_object(
    'acara', a.acara, 'ruang', a.ruang_kode, 'ruang_nama', r.nama, 'pic', a.pic, 'peserta', a.peserta,
    'mulai', to_char(a.mulai, 'HH24:MI'), 'selesai', to_char(a.selesai, 'HH24:MI'), 'tipe', a.tipe,
    'tanggal_awal', (select min(tanggal) from x), 'tanggal_akhir', (select max(tanggal) from x),
    'jumlah', (select count(distinct tanggal) from x),
    'jumlah_ruang', (select count(*) from rr),
    'ruang_daftar', (select jsonb_agg(rr.nama order by rr.urutan, rr.kode) from rr),
    'ruang_teks', (select private.pr_ringkas_ruang(array_agg(rr.kode order by rr.urutan, rr.kode)) from rr),
    'hari_ulang', (select to_jsonb(s.hari_ulang) from pesanruang.seri s where s.id = a.seri_id),
    'oleh', (select o.nama from core.orang o where o.id = private.orang_saya())
  ) || coalesce(p_tambahan, '{}')
  from a join pesanruang.ruang r on r.kode = a.ruang_kode
$$;

revoke all on function private.pr_ringkas_ruang(text[]), private.pr_data_email(bigint[], jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC: pesan (satu / banyak ruang)
create or replace function pesanruang.pesan(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  g         pesanruang.pengaturan;
  r         pesanruang.ruang;
  v_lvl     text := private.pr_level();
  v_admin   boolean;
  v_saya    uuid := private.orang_saya();
  v_mode    text := coalesce(nullif(p ->> 'mode', ''), 'harian');
  v_mulai   time;
  v_selesai time;
  v_tgl     date[];
  v_lewati  date[] := '{}';
  v_dilewati date[] := '{}';
  v_hari    smallint[];
  v_hari_kerja boolean := coalesce((p ->> 'hari_kerja')::boolean, false);
  v_peserta int;
  v_acara   text := btrim(coalesce(p ->> 'acara', ''));
  v_pic     text := btrim(coalesce(p ->> 'pic', ''));
  v_pemilik uuid;
  v_email   text;
  v_cc      jsonb;
  v_bentrok jsonb := '[]';
  v_seri    uuid;
  v_seri1   uuid;
  v_grup    uuid;
  v_ids     bigint[] := '{}';
  v_baru    bigint[];
  v_today   date := private.pr_hari_ini();
  v_menit   int;
  v_kode    text[];
  v_ruang   pesanruang.ruang[] := '{}';
  k         text;
begin
  if v_lvl is null or v_saya is null then
    raise exception 'Anda tidak memiliki akses memesan ruang. Masuk lewat portal MyDTGD dengan akun dosen/tendik.' using errcode = '42501';
  end if;
  v_admin := v_lvl in ('admin','superadmin');
  select * into g from pesanruang.pengaturan where id;

  if v_mode not in ('harian','berulang','periodik') then raise exception 'Jenis pemesanan tidak dikenal.' using errcode = '22023'; end if;

  -- Ruangan: p.ruang_list (banyak) atau p.ruang (satu)
  if jsonb_typeof(p -> 'ruang_list') = 'array' and jsonb_array_length(p -> 'ruang_list') > 0 then
    select array_agg(distinct btrim(x)) into v_kode from jsonb_array_elements_text(p -> 'ruang_list') x where btrim(x) <> '';
  elsif nullif(btrim(coalesce(p ->> 'ruang', '')), '') is not null then
    v_kode := array[btrim(p ->> 'ruang')];
  end if;
  if coalesce(cardinality(v_kode), 0) = 0 then raise exception 'Ruangan belum dipilih atau tidak tersedia.' using errcode = '22023'; end if;
  if cardinality(v_kode) > 20 then raise exception 'Maksimal 20 ruangan dalam satu pemesanan.' using errcode = '22023'; end if;
  foreach k in array v_kode loop
    select * into r from pesanruang.ruang where kode = k and aktif;
    if not found then raise exception 'Ruangan % tidak tersedia.', k using errcode = '22023'; end if;
  end loop;
  -- urut sesuai urutan tampilan ruang
  select array_agg(x order by x.urutan, x.kode) into v_ruang from pesanruang.ruang x where x.kode = any (v_kode);

  if v_acara = '' then raise exception 'Nama acara wajib diisi.' using errcode = '22023'; end if;
  if length(v_acara) > 500 then raise exception 'Nama acara terlalu panjang (maks 500 karakter).' using errcode = '22023'; end if;
  if v_pic = '' then raise exception 'PIC kegiatan wajib diisi.' using errcode = '22023'; end if;
  if length(v_pic) > 150 then raise exception 'Nama PIC terlalu panjang.' using errcode = '22023'; end if;
  begin
    v_peserta := nullif(btrim(coalesce(p ->> 'peserta', '')), '')::int;
  exception when others then raise exception 'Jumlah partisipan harus angka.' using errcode = '22023';
  end;
  if v_peserta is not null and (v_peserta < 0 or v_peserta > 100000) then
    raise exception 'Jumlah partisipan tidak valid.' using errcode = '22023';
  end if;

  v_mulai := private.pr_jam(p ->> 'mulai', 'Waktu mulai');
  v_selesai := private.pr_jam(p ->> 'selesai', 'Waktu selesai');
  if v_selesai <= v_mulai then raise exception 'Waktu selesai harus setelah waktu mulai.' using errcode = '22023'; end if;
  if v_mulai < g.jam_buka or v_selesai > g.jam_tutup then
    raise exception 'Waktu kegiatan harus di antara % dan %.', to_char(g.jam_buka, 'HH24:MI'), to_char(g.jam_tutup, 'HH24:MI') using errcode = '22023';
  end if;
  if (extract(minute from v_mulai)::int % g.langkah_menit) <> 0 or (extract(minute from v_selesai)::int % g.langkah_menit) <> 0 then
    raise exception 'Menit harus kelipatan %.', g.langkah_menit using errcode = '22023';
  end if;

  if v_mode = 'berulang' then
    select coalesce(array_agg(distinct x::smallint), '{}') into v_hari from jsonb_array_elements_text(coalesce(p -> 'hari_ulang', '[]')) x
    where x ~ '^[0-6]$';
  end if;
  v_tgl := private.pr_daftar_tanggal(v_mode, nullif(p ->> 'tanggal', '')::date, nullif(p ->> 'tanggal_awal', '')::date,
                                     nullif(p ->> 'tanggal_akhir', '')::date, v_hari, g.maks_hari_seri);

  -- Periodik hari kerja & lewati hari libur (hanya untuk seri; pemesanan harian tidak disaring)
  if v_mode <> 'harian' then
    if jsonb_typeof(p -> 'lewati_tanggal') = 'array' then
      begin
        select coalesce(array_agg(distinct x::date), '{}') into v_lewati from jsonb_array_elements_text(p -> 'lewati_tanggal') x
        where x ~ '^\d{4}-\d{2}-\d{2}$';
      exception when others then raise exception 'Daftar tanggal libur tidak valid.' using errcode = '22023';
      end;
    end if;
    select coalesce(array_agg(d order by d), '{}') into v_dilewati from unnest(v_tgl) d
    where d = any (v_lewati) or (v_mode = 'periodik' and v_hari_kerja and extract(isodow from d) >= 6);
    if cardinality(v_dilewati) > 0 then
      select coalesce(array_agg(d order by d), '{}') into v_tgl from unnest(v_tgl) d where not (d = any (v_dilewati));
      if cardinality(v_tgl) = 0 then
        raise exception 'Semua tanggal pada rentang tersebut adalah hari libur/akhir pekan. Tidak ada yang dipesan.' using errcode = '22023';
      end if;
    end if;
    if v_mode = 'periodik' and v_hari_kerja then v_hari := '{1,2,3,4,5}'; end if;
  end if;

  -- Aturan non-admin (kode lama + tanggal lampau)
  if not v_admin then
    if v_tgl[1] < v_today then
      raise exception 'Tanggal % sudah lewat. Pemesanan untuk tanggal lampau hanya bisa dilakukan admin.', to_char(v_tgl[1], 'DD-MM-YYYY') using errcode = '22023';
    end if;
    v_menit := extract(epoch from (v_selesai - v_mulai))::int / 60;
    if v_menit >= g.durasi_panjang_jam * 60 and v_tgl[1] - v_today < g.min_hari_durasi_panjang then
      raise exception 'Pemesanan ruang dengan waktu yang lama (% jam atau lebih) hanya dapat dilakukan paling lambat H-% acara. Untuk acara mendadak, silakan hubungi %.',
        trim(to_char(g.durasi_panjang_jam, 'FM990.9'), '.'), g.min_hari_durasi_panjang, g.kontak_admin using errcode = '22023';
    end if;
    foreach r in array v_ruang loop
      if r.kapasitas is not null and coalesce(v_peserta, 0) > r.kapasitas then
        raise exception 'Kapasitas ruangan % maksimal % orang, sedangkan jumlah partisipan % orang.%', r.nama, r.kapasitas, v_peserta,
          case when cardinality(v_ruang) > 1 then ' Untuk banyak ruang, isi jumlah partisipan per ruang.' else '' end using errcode = '22023';
      end if;
    end loop;
  end if;

  -- Pemilik: diri sendiri, atau (admin) orang lain yang terdaftar.
  v_pemilik := v_saya;
  if v_admin and nullif(btrim(p ->> 'pemilik_email'), '') is not null then
    select o.id into v_pemilik from core.orang o where o.email = lower(btrim(p ->> 'pemilik_email')) and o.aktif;
    if v_pemilik is null then raise exception 'Pemilik pesanan % tidak terdaftar di MyDTGD.', p ->> 'pemilik_email' using errcode = '22023'; end if;
  end if;
  select o.email into v_email from core.orang o where o.id = v_pemilik;
  v_cc := private.pr_susun_cc(p, v_email);

  -- Kunci semua ruang (urutan tetap → tanpa deadlock), lalu cek bentrok SEMUA ruang sebelum menyimpan apa pun.
  foreach k in array (select array_agg(x order by x) from unnest(v_kode) x) loop
    perform pg_advisory_xact_lock(hashtext('pesanruang:' || k));
  end loop;
  foreach r in array v_ruang loop
    if r.cek_bentrok then
      v_bentrok := v_bentrok || private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai);
    end if;
  end loop;
  if jsonb_array_length(v_bentrok) > 0 then
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok);
  end if;

  if cardinality(v_ruang) > 1 then v_grup := gen_random_uuid(); end if;
  begin
    foreach r in array v_ruang loop
      v_seri := null;
      if v_mode <> 'harian' then
        insert into pesanruang.seri (mode, tanggal_awal, tanggal_akhir, hari_ulang, dibuat_oleh)
        values (v_mode, v_tgl[1], v_tgl[cardinality(v_tgl)], coalesce(v_hari, '{}'), v_saya)
        returning id into v_seri;
        v_seri1 := coalesce(v_seri1, v_seri);
      end if;
      with ins as (
        insert into pesanruang.pesanan (seri_id, grup_id, tipe, tanggal, mulai, selesai, ruang_kode, acara, pic, peserta,
                                        pemilik_id, email_pemilik, cc, cc_label, dibuat_oleh)
        select v_seri, v_grup, v_mode, d, v_mulai, v_selesai, r.kode, v_acara, v_pic, v_peserta, v_pemilik, v_email,
               coalesce((select array_agg(x) from jsonb_array_elements_text(v_cc -> 'cc') x), '{}'), v_cc ->> 'label', v_saya
        from unnest(v_tgl) d
        returning id
      ) select array_agg(id order by id) into v_baru from ins;
      v_ids := v_ids || v_baru;
    end loop;
  exception when exclusion_violation then
    v_bentrok := '[]';
    foreach r in array v_ruang loop
      if r.cek_bentrok then v_bentrok := v_bentrok || private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai); end if;
    end loop;
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok);
  end;

  if coalesce((p ->> 'kirim_email')::boolean, true) then
    perform private.pr_antre('baru', v_ids, v_email,
      coalesce((select array_agg(x) from jsonb_array_elements_text(v_cc -> 'cc') x), '{}')
        || case when v_pemilik <> v_saya then array[private.email_saya()] else '{}' end,
      case when cardinality(v_dilewati) > 0 then jsonb_build_object('dilewati', to_jsonb(v_dilewati)) else '{}' end);
  end if;
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids), 'ids', to_jsonb(v_ids), 'seri_id', v_seri1, 'grup_id', v_grup,
                            'jumlah_ruang', cardinality(v_ruang), 'jumlah_tanggal', cardinality(v_tgl),
                            'dilewati', to_jsonb(v_dilewati), 'email', coalesce((p ->> 'kirim_email')::boolean, true));
end $$;

-- ---------------------------------------------------------------- RPC: ubah (+ lingkup 'grup')
create or replace function pesanruang.ubah(p_id bigint, p jsonb, p_versi int, p_lingkup text default 'satu')
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  g          pesanruang.pengaturan;
  x          pesanruang.pesanan;
  r          pesanruang.ruang;
  v_admin    boolean := private.pr_admin();
  v_saya     uuid := private.orang_saya();
  v_ids      bigint[];
  v_tgl      date[];
  v_tgl_baru date;
  v_mulai    time;
  v_selesai  time;
  v_acara    text;
  v_pic      text;
  v_peserta  int;
  v_pemilik  uuid;
  v_email    text;
  v_bentrok  jsonb := '[]';
  v_today    date := private.pr_hari_ini();
  v_jadwal_berubah boolean;
  v_menit    int;
  v_kap      record;
  k          text;
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if v_saya is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat mengubah pesanan milik sendiri.' using errcode = '42501';
  end if;
  if p_versi is not null and p_versi <> x.versi then
    raise exception 'Agenda ini baru saja diubah orang lain. Muat ulang lalu coba lagi.' using errcode = '40001';
  end if;
  if p_lingkup not in ('satu','seri','grup') then raise exception 'Lingkup perubahan tidak dikenal.' using errcode = '22023'; end if;
  if p_lingkup = 'grup' and x.grup_id is null then p_lingkup := 'seri'; end if;
  if p_lingkup = 'seri' and x.seri_id is null then p_lingkup := 'satu'; end if;
  select * into g from pesanruang.pengaturan where id;

  v_acara := btrim(coalesce(p ->> 'acara', x.acara));
  v_pic := btrim(coalesce(p ->> 'pic', x.pic));
  if v_acara = '' or length(v_acara) > 500 then raise exception 'Nama acara wajib diisi (maks 500 karakter).' using errcode = '22023'; end if;
  if v_pic = '' or length(v_pic) > 150 then raise exception 'PIC kegiatan wajib diisi (maks 150 karakter).' using errcode = '22023'; end if;
  begin
    v_peserta := case when p ? 'peserta' then nullif(btrim(coalesce(p ->> 'peserta', '')), '')::int else x.peserta end;
  exception when others then raise exception 'Jumlah partisipan harus angka.' using errcode = '22023';
  end;
  if v_peserta is not null and (v_peserta < 0 or v_peserta > 100000) then raise exception 'Jumlah partisipan tidak valid.' using errcode = '22023'; end if;
  select * into r from pesanruang.ruang where kode = coalesce(nullif(p ->> 'ruang', ''), x.ruang_kode);
  if not found or (not r.aktif and r.kode <> x.ruang_kode) then raise exception 'Ruangan tidak tersedia.' using errcode = '22023'; end if;
  if p_lingkup = 'grup' and r.kode <> x.ruang_kode then
    raise exception 'Ruangan tidak dapat diganti sekaligus untuk semua ruang dalam grup. Pilih "Hanya agenda ini" untuk memindah ruangan.' using errcode = '22023';
  end if;
  v_mulai := case when p ? 'mulai' then private.pr_jam(p ->> 'mulai', 'Waktu mulai') else x.mulai end;
  v_selesai := case when p ? 'selesai' then private.pr_jam(p ->> 'selesai', 'Waktu selesai') else x.selesai end;
  if v_selesai <= v_mulai then raise exception 'Waktu selesai harus setelah waktu mulai.' using errcode = '22023'; end if;
  if v_mulai < g.jam_buka or v_selesai > g.jam_tutup then
    raise exception 'Waktu kegiatan harus di antara % dan %.', to_char(g.jam_buka, 'HH24:MI'), to_char(g.jam_tutup, 'HH24:MI') using errcode = '22023';
  end if;
  if (extract(minute from v_mulai)::int % g.langkah_menit) <> 0 or (extract(minute from v_selesai)::int % g.langkah_menit) <> 0 then
    raise exception 'Menit harus kelipatan %.', g.langkah_menit using errcode = '22023';
  end if;

  if p_lingkup = 'satu' then
    v_ids := array[x.id];
    v_tgl_baru := coalesce(nullif(p ->> 'tanggal', '')::date, x.tanggal);
    v_tgl := array[v_tgl_baru];
  elsif p_lingkup = 'seri' then
    select array_agg(id order by tanggal), array_agg(tanggal order by tanggal) into v_ids, v_tgl
    from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
    perform 1 from pesanruang.pesanan where id = any (v_ids) for update;
  else
    select array_agg(id order by tanggal, ruang_kode), array_agg(distinct tanggal) into v_ids, v_tgl
    from pesanruang.pesanan where grup_id = x.grup_id and tanggal >= x.tanggal;
    perform 1 from pesanruang.pesanan where id = any (v_ids) for update;
  end if;

  v_jadwal_berubah := r.kode <> x.ruang_kode or v_mulai <> x.mulai or v_selesai <> x.selesai or v_tgl[1] <> x.tanggal;
  if not v_admin then
    if x.tanggal < v_today or v_tgl[1] < v_today then
      raise exception 'Agenda pada tanggal yang sudah lewat hanya bisa diubah admin.' using errcode = '22023';
    end if;
    v_menit := extract(epoch from (v_selesai - v_mulai))::int / 60;
    if v_jadwal_berubah and v_menit >= g.durasi_panjang_jam * 60 and v_tgl[1] - v_today < g.min_hari_durasi_panjang then
      raise exception 'Pemesanan ruang dengan waktu yang lama (% jam atau lebih) hanya dapat dilakukan paling lambat H-% acara. Untuk acara mendadak, silakan hubungi %.',
        trim(to_char(g.durasi_panjang_jam, 'FM990.9'), '.'), g.min_hari_durasi_panjang, g.kontak_admin using errcode = '22023';
    end if;
    if p_lingkup = 'grup' then
      if v_peserta is distinct from x.peserta then
        select q.nama, q.kapasitas into v_kap from pesanruang.ruang q
        where q.kode in (select ruang_kode from pesanruang.pesanan where id = any (v_ids)) and q.kapasitas is not null
        order by q.kapasitas limit 1;
        if found and coalesce(v_peserta, 0) > v_kap.kapasitas then
          raise exception 'Kapasitas ruangan % maksimal % orang, sedangkan jumlah partisipan % orang. Isi jumlah partisipan per ruang.', v_kap.nama, v_kap.kapasitas, v_peserta using errcode = '22023';
        end if;
      end if;
    elsif (r.kode <> x.ruang_kode or v_peserta is distinct from x.peserta)
       and r.kapasitas is not null and coalesce(v_peserta, 0) > r.kapasitas then
      raise exception 'Kapasitas ruangan % maksimal % orang, sedangkan jumlah partisipan % orang.', r.nama, r.kapasitas, v_peserta using errcode = '22023';
    end if;
  end if;

  v_pemilik := x.pemilik_id; v_email := x.email_pemilik;
  if v_admin and nullif(btrim(p ->> 'pemilik_email'), '') is not null
     and lower(btrim(p ->> 'pemilik_email')) is distinct from coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik) then
    select o.id, o.email into v_pemilik, v_email from core.orang o where o.email = lower(btrim(p ->> 'pemilik_email')) and o.aktif;
    if v_pemilik is null then raise exception 'Pemilik pesanan % tidak terdaftar di MyDTGD.', p ->> 'pemilik_email' using errcode = '22023'; end if;
  end if;

  if p_lingkup = 'grup' then
    for k in select distinct q.ruang_kode from pesanruang.pesanan q where q.id = any (v_ids) order by 1 loop
      perform pg_advisory_xact_lock(hashtext('pesanruang:' || k));
    end loop;
    for k in select distinct q.ruang_kode from pesanruang.pesanan q join pesanruang.ruang rr on rr.kode = q.ruang_kode and rr.cek_bentrok
             where q.id = any (v_ids) order by 1 loop
      v_bentrok := v_bentrok || private.pr_cari_bentrok(k,
        (select array_agg(q.tanggal) from pesanruang.pesanan q where q.id = any (v_ids) and q.ruang_kode = k), v_mulai, v_selesai, v_ids);
    end loop;
  else
    perform pg_advisory_xact_lock(hashtext('pesanruang:' || r.kode));
    if r.cek_bentrok then
      v_bentrok := private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai, v_ids);
    end if;
  end if;
  if jsonb_array_length(v_bentrok) > 0 then
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok);
  end if;

  begin
    update pesanruang.pesanan set
      tanggal = case when p_lingkup = 'satu' then v_tgl_baru else tanggal end,
      ruang_kode = case when p_lingkup = 'grup' then ruang_kode else r.kode end,
      mulai = v_mulai, selesai = v_selesai, acara = v_acara, pic = v_pic, peserta = v_peserta,
      pemilik_id = v_pemilik, email_pemilik = v_email, bentrok_lama = false,
      tipe = case when p_lingkup = 'satu' and v_tgl_baru <> tanggal and seri_id is not null then 'harian' else tipe end,
      seri_id = case when p_lingkup = 'satu' and v_tgl_baru <> tanggal then null else seri_id end,
      grup_id = case when p_lingkup = 'satu' and v_tgl_baru <> tanggal then null else grup_id end,
      diubah_oleh = v_saya, versi = versi + 1
    where id = any (v_ids);
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai, v_ids));
  end;

  if coalesce((p ->> 'kirim_email')::boolean, false) then
    perform private.pr_antre('ubah', v_ids, v_email, x.cc, jsonb_build_object('sebelum', jsonb_build_object(
      'tanggal', x.tanggal, 'ruang', x.ruang_kode, 'mulai', to_char(x.mulai, 'HH24:MI'), 'selesai', to_char(x.selesai, 'HH24:MI'), 'acara', x.acara)));
  end if;
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids));
end $$;

-- ---------------------------------------------------------------- RPC: hapus (+ lingkup 'grup')
create or replace function pesanruang.hapus(p_id bigint, p_lingkup text default 'satu', p_kirim_email boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  x       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_ids   bigint[];
  v_seri  uuid[];
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if private.orang_saya() is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat menghapus pesanan milik sendiri.' using errcode = '42501';
  end if;
  if not v_admin and x.tanggal < private.pr_hari_ini() then
    raise exception 'Agenda yang sudah lewat hanya bisa dihapus admin.' using errcode = '22023';
  end if;
  if p_lingkup = 'grup' and x.grup_id is not null then
    select array_agg(id) into v_ids from pesanruang.pesanan where grup_id = x.grup_id and tanggal >= x.tanggal;
  elsif p_lingkup in ('seri','grup') and x.seri_id is not null then
    select array_agg(id) into v_ids from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
  else
    v_ids := array[x.id];
  end if;
  if p_kirim_email then
    perform private.pr_antre('batal', v_ids, coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik), x.cc);
  end if;
  select coalesce(array_agg(distinct q.seri_id), '{}') into v_seri from pesanruang.pesanan q where q.id = any (v_ids) and q.seri_id is not null;
  delete from pesanruang.pesanan where id = any (v_ids);
  delete from pesanruang.seri s where s.id = any (v_seri) and not exists (select 1 from pesanruang.pesanan q where q.seri_id = s.id);
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids));
end $$;

-- ---------------------------------------------------------------- RPC: atur_peserta (+ lingkup 'grup')
create or replace function pesanruang.atur_peserta(p_id bigint, p_peserta jsonb, p_lingkup text default 'satu', p_kirim_email boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  x        pesanruang.pesanan;
  v_admin  boolean := private.pr_admin();
  v_saya   uuid := private.orang_saya();
  v_ids    bigint[];
  v_bersih jsonb := '[]';
  v_baru   jsonb;
  v_email  text[];
  e        jsonb;
  v_j      text;
  v_n      text;
  v_pemilik_email text;
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if v_saya is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat mengatur peserta pada pesanan milik sendiri.' using errcode = '42501';
  end if;
  if not v_admin and x.tanggal < private.pr_hari_ini() then
    raise exception 'Agenda yang sudah lewat hanya bisa diubah admin.' using errcode = '22023';
  end if;
  if p_peserta is null or jsonb_typeof(p_peserta) <> 'array' then raise exception 'Daftar peserta tidak valid.' using errcode = '22023'; end if;
  for e in select * from jsonb_array_elements(p_peserta) loop
    v_j := e ->> 'jenis'; v_n := btrim(coalesce(e ->> 'nilai', ''));
    if v_j in ('dosen','tendik') then v_n := '';
    elsif v_j = 'lab' then
      if not exists (select 1 from core.dosen d where d.lab = v_n) then raise exception 'Lab "%" tidak dikenal.', v_n using errcode = '22023'; end if;
    elsif v_j = 'orang' then
      v_n := lower(v_n);
      if not exists (select 1 from core.orang o where o.email = v_n and o.aktif
                     and (exists (select 1 from core.dosen d where d.orang_id = o.id) or exists (select 1 from core.tendik t where t.orang_id = o.id))) then
        raise exception 'Peserta % tidak ada di daftar dosen/tendik.', v_n using errcode = '22023';
      end if;
    else
      raise exception 'Jenis peserta "%" tidak dikenal.', coalesce(v_j, '') using errcode = '22023';
    end if;
    if not v_bersih @> jsonb_build_array(jsonb_build_object('jenis', v_j, 'nilai', v_n)) then
      v_bersih := v_bersih || jsonb_build_array(jsonb_build_object('jenis', v_j, 'nilai', v_n));
    end if;
  end loop;
  if (select count(*) from jsonb_array_elements(v_bersih) z where z ->> 'jenis' = 'orang') > 100 then
    raise exception 'Peserta perorangan maksimal 100 orang.' using errcode = '22023';
  end if;

  if p_lingkup = 'grup' and x.grup_id is not null then
    select array_agg(id order by tanggal, ruang_kode) into v_ids from pesanruang.pesanan where grup_id = x.grup_id and tanggal >= x.tanggal;
  elsif p_lingkup in ('seri','grup') and x.seri_id is not null then
    select array_agg(id order by tanggal) into v_ids from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
  else
    v_ids := array[x.id];
  end if;

  -- tag yang baru ditambahkan (dibanding agenda ini) → untuk email undangan
  select coalesce(jsonb_agg(z), '[]') into v_baru from jsonb_array_elements(v_bersih) z
  where not exists (select 1 from pesanruang.peserta t where t.pesanan_id = x.id and t.jenis = z ->> 'jenis' and t.nilai = z ->> 'nilai');

  delete from pesanruang.peserta where pesanan_id = any (v_ids);
  insert into pesanruang.peserta (pesanan_id, jenis, nilai, dibuat_oleh)
  select i, z ->> 'jenis', z ->> 'nilai', v_saya from unnest(v_ids) i, jsonb_array_elements(v_bersih) z;

  if p_kirim_email and jsonb_array_length(v_baru) > 0 then
    v_pemilik_email := coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik);
    v_email := array(select u from unnest(private.pr_email_peserta(v_baru)) u
                     where u <> coalesce(v_pemilik_email, '') and not (u = any (x.cc)));
    if cardinality(v_email) > 150 then raise exception 'Penerima email undangan terlalu banyak (maks 150).' using errcode = '22023'; end if;
    if cardinality(v_email) > 0 then
      perform private.pr_antre('undangan', v_ids, coalesce(v_pemilik_email, private.email_saya()), v_email,
        jsonb_build_object('undangan_peserta', (select jsonb_agg(j ->> 'label') from jsonb_array_elements(private.pr_peserta_json(x.id, true)) j)));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'jumlah_agenda', cardinality(v_ids), 'jumlah_tag', jsonb_array_length(v_bersih),
                            'email', coalesce(cardinality(v_email), 0));
end $$;

-- ---------------------------------------------------------------- agenda(): + grup_id
create or replace function pesanruang.agenda(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_admin boolean := private.pr_admin();
  v_id    uuid    := private.orang_saya();
  v_email text    := private.email_saya();
  v_jenis text[]  := case when private.orang_saya() is not null then private.jenis_saya() else '{}' end;
  v_lab   text    := (select nullif(btrim(d.lab), '') from core.dosen d where d.orang_id = private.orang_saya());
begin
  if p_dari is null or p_sampai is null or p_sampai < p_dari then
    raise exception 'Rentang tanggal tidak valid.' using errcode = '22023';
  end if;
  if p_sampai - p_dari > 100 then
    raise exception 'Rentang agenda maksimal 100 hari per permintaan.' using errcode = '22023';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', x.id, 'seri_id', x.seri_id, 'grup_id', x.grup_id, 'tipe', x.tipe, 'tanggal', x.tanggal,
            'mulai', to_char(x.mulai, 'HH24:MI'), 'selesai', to_char(x.selesai, 'HH24:MI'),
            'ruang', x.ruang_kode, 'acara', x.acara, 'pic', x.pic, 'peserta', x.peserta, 'versi', x.versi,
            'saya', x.saya, 'ubah', v_admin or x.saya, 'bentrok_lama', x.bentrok_lama,
            'diundang', not x.saya and v_id is not null and (v_email = any (x.cc) or exists (
               select 1 from pesanruang.peserta t where t.pesanan_id = x.id and (
                 (t.jenis = 'dosen' and 'dosen' = any (v_jenis)) or (t.jenis = 'tendik' and 'tendik' = any (v_jenis))
                 or (t.jenis = 'lab' and 'dosen' = any (v_jenis) and t.nilai = v_lab) or (t.jenis = 'orang' and t.nilai = v_email)))),
            'bertag', exists (select 1 from pesanruang.peserta t where t.pesanan_id = x.id))
          order by x.tanggal, x.mulai, x.ruang_kode), '[]')
    from (select p.*, (v_email is not null and case when p.pemilik_id is not null then p.pemilik_id = v_id
                                                  else p.email_pemilik = v_email end) as saya
          from pesanruang.pesanan p where p.tanggal between p_dari and p_sampai) x);
end $$;

-- ---------------------------------------------------------------- rincian(): + info grup
create or replace function pesanruang.rincian(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  p       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_hak   boolean;
  v       jsonb;
  s       pesanruang.seri;
begin
  select * into p from pesanruang.pesanan where id = p_id;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  v_hak := v_admin or private.pr_milik(p);
  v := private.pr_json(p, v_admin);
  if p.seri_id is not null then
    select * into s from pesanruang.seri where id = p.seri_id;
    v := v || jsonb_build_object('seri', jsonb_build_object('mode', s.mode, 'tanggal_awal', s.tanggal_awal,
            'tanggal_akhir', s.tanggal_akhir, 'hari_ulang', s.hari_ulang,
            'jumlah', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id),
            'berikutnya', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id and x.tanggal >= p.tanggal)));
  end if;
  if p.grup_id is not null then
    v := v || jsonb_build_object('grup', (
      with q as (select z.ruang_kode, z.tanggal from pesanruang.pesanan z where z.grup_id = p.grup_id),
      rr as (select r.kode, r.urutan from pesanruang.ruang r where r.kode in (select q.ruang_kode from q))
      select jsonb_build_object('id', p.grup_id,
               'ruang', (select jsonb_agg(rr.kode order by rr.urutan, rr.kode) from rr),
               'ruang_teks', (select private.pr_ringkas_ruang(array_agg(rr.kode order by rr.urutan, rr.kode)) from rr),
               'jumlah', (select count(*) from q),
               'berikutnya', (select count(*) from q where q.tanggal >= p.tanggal),
               'tanggal_berikutnya', (select count(distinct q.tanggal) from q where q.tanggal >= p.tanggal))));
  end if;
  v := v || jsonb_build_object('peserta', private.pr_peserta_json(p.id, private.pr_level() is not null),
                               'peran', private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc));
  if v_hak then
    v := v || jsonb_build_object(
      'pemilik', jsonb_build_object('email', coalesce((select o.email from core.orang o where o.id = p.pemilik_id), p.email_pemilik),
                                   'nama', (select o.nama from core.orang o where o.id = p.pemilik_id)),
      'cc', to_jsonb(p.cc), 'cc_label', p.cc_label,
      'cc_nama', (select coalesce(jsonb_agg(jsonb_build_object('email', e, 'nama', o.nama) order by u.n), '[]')
                  from unnest(p.cc) with ordinality u(e, n) left join core.orang o on o.email = u.e),
      'dibuat', jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'at', p.created_at, 'sumber', p.sumber),
      'diubah', case when p.diubah_oleh is not null then jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.diubah_oleh), 'at', p.updated_at) end);
  end if;
  return v;
end $$;

-- ---------------------------------------------------------------- Pengingat portal: agenda sama di beberapa ruang = satu agenda
create or replace function core.ringkasan_saya()
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_me      uuid := private.orang_saya();
  v_email   text := private.email_saya();
  v_now     timestamp := (now() at time zone 'Asia/Jakarta');
  v_hari    date := (now() at time zone 'Asia/Jakarta')::date;
  v_jam     time := (now() at time zone 'Asia/Jakarta')::time;
  v_senin   date := date_trunc('week', (now() at time zone 'Asia/Jakarta'))::date;
  r_pen jsonb; r_asi jsonb; r_por jsonb; r_ris jsonb; r_age jsonb;
  n1 int; n2 int; n3 int; n4 int; n5 int; n6 int; d1 date; x jsonb; v_per uuid; v_txt text;
  a_hari jsonb; t_hari jsonb; v_jam_thl numeric; v_daftar jsonb;
begin
  if v_me is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;

  -- ------------------------------------------------------------ 1. PENILAIAN (SIPINTAS)
  if private.level_akses('sipintas') is not null then
    begin
      -- Skripsi / tesis / disertasi: ujian dijadwalkan, belum dikunci, nilai saya belum final
      select coalesce(jsonb_object_agg(jenis, n), '{}'), coalesce(sum(n), 0), min(t)
        into x, n1, d1
        from (select k.jenis, count(*)::int as n,
                     min(k.tanggal) filter (where k.tanggal >= v_hari) as t
                from sipintas.v_kartu_ujian k
               where k.peran_saya is not null and k.status_ujian = 'dijadwalkan'
                 and not k.dikunci and k.penilaian_saya_final is not true
               group by k.jenis) q;
      -- Kemah Kerja, Kerja Praktik, PRGG (aturan sama dengan beranda SIPINTAS)
      begin
        select count(*) into n2 from sipintas.v_kk_kartu k
         where k.dibuka and k.status <> 'final' and not coalesce(k.periode_dikunci, false);
      exception when others then n2 := 0; end;
      begin
        select count(*) into n3 from sipintas.v_kp_kartu k
         where not coalesce(k.periode_dikunci, false)
           and exists (select 1 from jsonb_array_elements(coalesce(k.penilaian, '[]'::jsonb)) e
                        where (e ->> 'dibuka')::boolean and coalesce(e ->> 'status', '') <> 'final');
      exception when others then n3 := 0; end;
      begin
        select count(*) into n4 from sipintas.v_prgg_kartu k
         where k.status <> 'final' and not coalesce(k.periode_dikunci, false);
      exception when others then n4 := 0; end;

      x := x || jsonb_strip_nulls(jsonb_build_object(
             'kk', nullif(n2, 0), 'kp', nullif(n3, 0), 'prgg', nullif(n4, 0)));
      r_pen := jsonb_build_object(
        'menunggu', n1 + n2 + n3 + n4,
        'rincian', x,
        'ujian_terdekat', d1);
    exception when others then
      r_pen := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 2. ASISTEN (Sistem Asisten)
  if private.level_akses('sistemasisten') is not null then
    begin
      select p.id, p.nama into v_per, v_txt from sistemasisten.periode p where p.aktif limit 1;

      -- Sebagai dosen pengampu kelas di periode aktif
      select count(*) filter (where d.status = 'menunggu'),
             count(*) filter (where d.status = 'diterima')
        into n1, n2
        from sistemasisten.pendaftaran d
        join sistemasisten.kelas k on k.id = d.kelas_id
        join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id and kd.orang_id = v_me
       where k.periode_id = v_per;
      select count(*) into n3
        from sistemasisten.logbook l
        join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id and d.status = 'diterima'
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
        join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id and kd.orang_id = v_me
       where l.catatan_dosen is null and l.tanggal between v_hari - 14 and v_hari;

      -- Sebagai asisten (mahasiswa diterima di periode aktif)
      select count(distinct d.id), count(l.id) filter (where l.tanggal >= v_senin and l.tanggal <= v_hari)
        into n4, n5
        from sistemasisten.pendaftaran d
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
        left join sistemasisten.logbook l on l.pendaftaran_id = d.id
       where d.orang_id = v_me and d.status = 'diterima';

      select coalesce(jsonb_agg(distinct l.tanggal order by l.tanggal), '[]')
        into a_hari
        from sistemasisten.logbook l
        join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id and d.orang_id = v_me and d.status = 'diterima'
        join sistemasisten.kelas k on k.id = d.kelas_id and k.periode_id = v_per
       where l.tanggal between v_senin and v_senin + 6;

      -- Sebagai THL: logbook hari ini & minggu ini
      select count(*) into n6 from sistemasisten.thl_logbook t where t.orang_id = v_me and t.tanggal = v_hari;
      select coalesce(jsonb_agg(distinct t.tanggal order by t.tanggal), '[]'), coalesce(sum(t.jumlah_jam), 0)
        into t_hari, v_jam_thl
        from sistemasisten.thl_logbook t
       where t.orang_id = v_me and t.tanggal between v_senin and v_senin + 6;

      r_asi := jsonb_build_object(
        'periode', v_txt,
        'pendaftaran_buka', coalesce((select p.pendaftaran = 'buka' from sistemasisten.periode p where p.id = v_per), false),
        'dosen', case when exists (select 1 from sistemasisten.kelas_dosen kd join sistemasisten.kelas k on k.id = kd.kelas_id
                                   where kd.orang_id = v_me and k.periode_id = v_per)
                      then jsonb_build_object('pendaftar_menunggu', n1, 'asisten_aktif', n2, 'logbook_belum_dicek', n3) end,
        'asisten', case when n4 > 0 then jsonb_build_object('kelas', n4, 'logbook_minggu_ini', n5, 'hari_terisi', a_hari) end,
        'thl', case when 'thl' = any (private.jenis_saya())
                    then jsonb_build_object('logbook_hari_ini', n6 > 0, 'hari_terisi', t_hari, 'jam_minggu_ini', v_jam_thl) end,
        'senin', v_senin, 'hari_ini', v_hari);
    exception when others then
      r_asi := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 3. PORTOFOLIO (SIPORTO)
  if private.level_akses('siporto') is not null then
    begin
      -- MK yang saya ampu pada semester aktif + semester yang dibuka admin.
      -- "Sudah" bila ada portofolio kelas reguler (bukan IUP) — sama dengan beranda SIPORTO.
      select count(*) filter (where not q.sudah), count(*),
             (select g.semester_aktif from siporto.pengaturan g where g.id)
        into n1, n2, v_txt
        from (select w.id,
                     exists (select 1 from siporto.portofolio p where p.penawaran_id = w.id and p.kelas <> 'IUP') as sudah
                from siporto.penawaran w
                join siporto.mata_kuliah m on m.id = w.mk_id
                join siporto.pengampu g on g.penawaran_id = w.id and g.orang_id = v_me
               where m.sumber_sipintas is null
                 and w.semester in (select unnest(s.semester_aktif || s.semester_buka) from siporto.pengaturan s where s.id)
             ) q;
      r_por := jsonb_build_object('belum', n1, 'mk_diampu', n2, 'semester', v_txt,
                                  'label_semester', private.sp_label_semester(v_txt));
    exception when others then
      r_por := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 4. RISET (SIRISMA)
  if private.level_akses('sirisma') is not null then
    begin
      with mine as (
        select a.* from sirisma.artikel a
         where a.pemilik_id = v_me
            or exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me))
      select count(*) filter (where status <> 'published'),
             count(*) filter (where status <> 'published' and updated_at < now() - interval '30 days'),
             count(*) filter (where not urutan_dicek),
             count(*) filter (where status = 'published' and tahun = extract(year from v_hari)::int)
        into n1, n2, n3, n4
        from mine;
      r_ris := jsonb_build_object('berjalan', n1, 'perlu_update', n2, 'cek_urutan', n3, 'terbit_tahun_ini', n4);
    exception when others then
      r_ris := jsonb_build_object('galat', true);
    end;
  end if;

  -- ------------------------------------------------------------ 5. AGENDA HARI INI (Pesan Ruang)
  -- (6 Des 2026) Agenda yang sama di beberapa ruang (mis. UAS di III.1–III.7) dihitung SATU agenda:
  -- dikelompokkan menurut jam mulai, jam selesai, dan nama acara.
  if private.level_akses('pesanruang') is not null then
    begin
      with h as (
        select p.acara, p.mulai, p.selesai, p.ruang_kode, coalesce(r.urutan, 50) urutan,
               private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc) peran,
               to_char(p.mulai, 'HH24MI') || to_char(p.selesai, 'HH24MI') || lower(btrim(p.acara)) kunci
          from pesanruang.pesanan p left join pesanruang.ruang r on r.kode = p.ruang_kode
         where p.tanggal = v_hari),
      g as (
        select min(h.acara) acara, min(h.mulai) mulai, min(h.selesai) selesai,
               private.pr_ringkas_ruang(array_agg(h.ruang_kode order by h.urutan, h.ruang_kode)) ruang,
               count(*) jumlah_ruang,
               case when bool_or(h.peran = 'pemesan') then 'pemesan' when bool_or(h.peran = 'undangan') then 'undangan' end peran
          from h group by h.kunci)
      select count(*), count(*) filter (where g.peran is not null), count(*) filter (where g.peran = 'undangan'),
             (select jsonb_build_object('acara', b.acara, 'ruang', b.ruang, 'jumlah_ruang', b.jumlah_ruang,
                                        'mulai', to_char(b.mulai, 'HH24:MI'), 'selesai', to_char(b.selesai, 'HH24:MI'),
                                        'berlangsung', b.mulai <= v_jam, 'peran', b.peran)
                from g b where b.peran is not null and b.selesai > v_jam order by b.mulai limit 1),
             coalesce((select jsonb_agg(jsonb_build_object('acara', q.acara, 'ruang', q.ruang, 'jumlah_ruang', q.jumlah_ruang,
                                                           'mulai', to_char(q.mulai, 'HH24:MI'), 'selesai', to_char(q.selesai, 'HH24:MI'),
                                                           'peran', q.peran) order by q.mulai)
                         from (select * from g c where c.peran is not null order by c.mulai limit 8) q), '[]')
        into n1, n2, n3, x, v_daftar
        from g;
      r_age := jsonb_build_object('tanggal', v_hari, 'jam_sekarang', to_char(v_jam, 'HH24:MI'),
        'agenda_saya', n2, 'agenda_undangan', n3, 'agenda_departemen', n1, 'berikutnya', x, 'daftar', v_daftar);
    exception when others then
      r_age := jsonb_build_object('galat', true);
    end;
  end if;

  return jsonb_build_object(
    'dibuat', v_now,
    'penilaian', r_pen, 'asisten', r_asi, 'portofolio', r_por, 'riset', r_ris, 'agenda', r_age);
end $$;
revoke all on function core.ringkasan_saya() from public, anon;
grant execute on function core.ringkasan_saya() to authenticated;
revoke all on function pesanruang.atur_peserta(bigint, jsonb, text, boolean) from public, anon;
grant execute on function pesanruang.atur_peserta(bigint, jsonb, text, boolean) to authenticated, service_role;
revoke all on function pesanruang.agenda(date, date), pesanruang.rincian(bigint) from public;
grant execute on function pesanruang.agenda(date, date), pesanruang.rincian(bigint) to anon, authenticated, service_role;
revoke all on function pesanruang.pesan(jsonb), pesanruang.ubah(bigint, jsonb, int, text), pesanruang.hapus(bigint, text, boolean) from public, anon;
grant execute on function pesanruang.pesan(jsonb), pesanruang.ubah(bigint, jsonb, int, text), pesanruang.hapus(bigint, text, boolean) to authenticated, service_role;

notify pgrst, 'reload schema';
