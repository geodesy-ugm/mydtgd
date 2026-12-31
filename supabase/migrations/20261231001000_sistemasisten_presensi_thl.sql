-- =====================================================================
-- MyDTGD v2.0 - SISTEM ASISTEN: presensi datang/pulang THL berbasis lokasi (31 Des 2026)
-- Jalankan SETELAH 20261128000100_sistemasisten_disiplin_akhir.sql. Murni ASCII, aman dijalankan ulang.
--
-- Permintaan Sekprodi S1 (Pak Cecep) dan Calvin, 31 Des 2026:
--  1. THL/paruh waktu presensi datang di kampus, lalu presensi pulang di kampus sambil mengisi logbook hari itu.
--  2. Jam datang & pulang = waktu server (WIB), tidak lagi diketik THL.
--  3. Logbook THL tidak bisa diisi, diubah, atau dihapus mundur (sebelumnya bebas: keputusan 23 Nov 2026 dicabut).
--  4. Asisten praktikum/tutor TIDAK berubah (tetap fleksibel, dan memang sudah tidak bisa backdate).
--
-- Cara kerja:
--  * thl_presensi = bukti kehadiran (waktu server, jarak dari titik presensi, akurasi GPS). Baris thl_logbook baru
--    terbentuk saat presensi PULANG, jadi rekap, laporan, dan pengingat portal yang membaca thl_logbook tidak berubah.
--  * Lokasi dibaca browser (GPS perangkat) dan DIPERIKSA DI SINI, bukan di browser. Koordinat THL tidak disimpan:
--    hanya jarak ke titik presensi dan akurasinya (minimalisasi data pribadi, UU PDP).
--  * Lupa presensi pulang sampai hari berganti: jam kerja hari itu tidak dihitung, hanya pemantau THL yang bisa
--    mengoreksi (wajib alasan, tercatat siapa dan kapan).
--  * Pemantau THL (superadmin, admin, cecep.pratama@) bisa: mengubah titik/radius, mematikan kewajiban lokasi bila GPS
--    bermasalah, mencatat kehadiran manual (tugas luar kampus), mengoreksi, dan menghapus catatan yang salah.
-- =====================================================================

-- ---------------------------------------------------------------- pengaturan titik presensi
-- Titik bawaan: Departemen Teknik Geodesi FT UGM, Jl. Grafika Bulaksumur No.2 (Google Places, 31 Des 2026).
alter table sistemasisten.pengaturan
  add column if not exists presensi_tempat  text not null default 'Departemen Teknik Geodesi FT UGM',
  add column if not exists presensi_lat     double precision not null default -7.7640957,
  add column if not exists presensi_lng     double precision not null default 110.3726583,
  add column if not exists presensi_radius  integer not null default 150,
  add column if not exists presensi_akurasi integer not null default 150,
  add column if not exists presensi_wajib   boolean not null default true;
alter table sistemasisten.pengaturan drop constraint if exists pengaturan_presensi_cek;
alter table sistemasisten.pengaturan add constraint pengaturan_presensi_cek check (
  btrim(presensi_tempat) <> '' and presensi_lat between -11.5 and 6.5 and presensi_lng between 94.5 and 141.5
  and presensi_radius between 30 and 5000 and presensi_akurasi between 20 and 1000);
comment on column sistemasisten.pengaturan.presensi_radius is 'Radius area presensi THL dari titik (meter).';
comment on column sistemasisten.pengaturan.presensi_akurasi is 'Batas akurasi GPS (meter). Lokasi yang lebih kabur dari ini ditolak.';
comment on column sistemasisten.pengaturan.presensi_wajib is 'false = presensi dari luar area / tanpa GPS tetap tercatat, dengan tanda.';

-- ---------------------------------------------------------------- bukti kehadiran
create table if not exists sistemasisten.thl_presensi (
  id              uuid primary key default gen_random_uuid(),
  orang_id        uuid not null references core.orang(id),
  pekerjaan_id    uuid not null references sistemasisten.thl_pekerjaan(id) on delete restrict,
  tanggal         date not null,
  masuk_at        timestamptz not null default now(),
  masuk_area      text not null check (masuk_area in ('di_area', 'luar_area', 'tanpa_lokasi')),
  masuk_jarak     integer check (masuk_jarak >= 0),
  masuk_akurasi   integer check (masuk_akurasi >= 0),
  pulang_at       timestamptz,
  pulang_area     text check (pulang_area in ('di_area', 'luar_area', 'tanpa_lokasi')),
  pulang_jarak    integer check (pulang_jarak >= 0),
  pulang_akurasi  integer check (pulang_akurasi >= 0),
  logbook_id      uuid unique references sistemasisten.thl_logbook(id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  check (pulang_at is null or pulang_at > masuk_at)
);
comment on table sistemasisten.thl_presensi is
  'Presensi THL. Terbuka = pulang_at & logbook_id kosong; bila tanggalnya sudah lewat = lupa presensi pulang.';
-- Satu orang hanya punya satu sesi terbuka per hari (ketukan ganda / dua perangkat).
create unique index if not exists thl_presensi_terbuka_idx on sistemasisten.thl_presensi (orang_id, tanggal)
  where pulang_at is null and logbook_id is null;
create index if not exists thl_presensi_tanggal_idx on sistemasisten.thl_presensi (tanggal);
create index if not exists thl_presensi_orang_idx on sistemasisten.thl_presensi (orang_id, tanggal);

alter table sistemasisten.thl_logbook
  add column if not exists dikoreksi_oleh  uuid references core.orang(id),
  add column if not exists dikoreksi_at    timestamptz,
  add column if not exists alasan_koreksi  text;
comment on column sistemasisten.thl_logbook.sumber is
  'presensi = dari presensi datang/pulang; koreksi = dicatat pemantau THL; sistem/impor = isian manual sebelum 31 Des 2026.';

drop trigger if exists trg_upd on sistemasisten.thl_presensi;
create trigger trg_upd before update on sistemasisten.thl_presensi for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sistemasisten.thl_presensi;
create trigger trg_audit after insert or update or delete on sistemasisten.thl_presensi for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sistemasisten.pengaturan;
create trigger trg_audit after update on sistemasisten.pengaturan for each row execute function private.catat_audit();

alter table sistemasisten.thl_presensi enable row level security;
revoke all on sistemasisten.thl_presensi from public, anon, authenticated;

-- =====================================================================
-- Fungsi bantu
-- =====================================================================
create or replace function private.sa_cek_pemantau()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Hanya pemantau THL atau admin.' using errcode = '42501'; end if;
  return private.orang_saya();
end $$;

create or replace function private.sa_anggota_pekerjaan(p_orang uuid, p_pekerjaan uuid, p_hanya_aktif boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan pk on pk.id = a.pekerjaan_id
                 where a.orang_id = p_orang and a.pekerjaan_id = p_pekerjaan and (pk.aktif or not p_hanya_aktif))
$$;

-- Jarak dua titik (haversine, meter).
create or replace function private.sa_jarak_m(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision)
returns double precision language sql immutable set search_path = '' as $$
  select 2 * 6371008.8 * asin(least(1, sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2) + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2))))
$$;

create or replace function private.sa_teks_jarak(m double precision)
returns text language sql immutable set search_path = '' as $$
  select case when m < 1000 then round(m)::text || ' m'
              else replace(rtrim(rtrim(round((m / 1000)::numeric, 1)::text, '0'), '.'), '.', ',') || ' km' end
$$;

-- Periksa lokasi perangkat {lat, lng, akurasi} terhadap titik presensi.
-- Wajib lokasi: di luar area / kabur / tidak terbaca = ditolak (hint: lokasi | akurasi | area, dipakai UI untuk petunjuk).
-- Tidak wajib: dicatat dengan tanda.
create or replace function private.sa_cek_lokasi(p jsonb, out area text, out jarak integer, out akurasi integer)
language plpgsql stable security definer set search_path = '' as $$
declare
  g sistemasisten.pengaturan;
  v_lat double precision; v_lng double precision; v_ak double precision; v_j double precision;
begin
  select * into g from sistemasisten.pengaturan where id;
  begin
    v_lat := (p ->> 'lat')::double precision; v_lng := (p ->> 'lng')::double precision; v_ak := (p ->> 'akurasi')::double precision;
  exception when others then v_lat := null;
  end;
  -- NaN dianggap lebih besar dari angka apa pun di Postgres, jadi ikut tertolak di sini.
  if v_lat is null or v_lng is null or v_ak is null or not (abs(v_lat) <= 90 and abs(v_lng) <= 180 and v_ak >= 0 and v_ak < 1e8) then
    if g.presensi_wajib then
      raise exception 'Lokasi perangkat tidak terbaca. Nyalakan GPS dan izinkan akses lokasi di browser, lalu coba lagi.' using hint = 'lokasi';
    end if;
    area := 'tanpa_lokasi';
    return;
  end if;
  v_j := private.sa_jarak_m(v_lat, v_lng, g.presensi_lat, g.presensi_lng);
  if g.presensi_wajib and v_ak > g.presensi_akurasi then
    raise exception 'Lokasi perangkat kurang akurat (% %, batas % m).', chr(177), private.sa_teks_jarak(v_ak), g.presensi_akurasi using hint = 'akurasi';
  end if;
  if g.presensi_wajib and v_j > g.presensi_radius then
    raise exception 'Anda berada % % dari %. Presensi hanya bisa dilakukan dalam radius % m.', chr(177), private.sa_teks_jarak(v_j),
      g.presensi_tempat, g.presensi_radius using hint = 'area';
  end if;
  area := case when v_j <= g.presensi_radius and v_ak <= g.presensi_akurasi then 'di_area' else 'luar_area' end;
  jarak := round(v_j)::integer;
  akurasi := round(v_ak)::integer;
end $$;

create or replace function private.sa_presensi_json(p_titik boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('tempat', g.presensi_tempat, 'radius', g.presensi_radius, 'akurasi', g.presensi_akurasi, 'wajib', g.presensi_wajib)
         || case when p_titik then jsonb_build_object('lat', g.presensi_lat, 'lng', g.presensi_lng) else '{}'::jsonb end
  from sistemasisten.pengaturan g where g.id
$$;

create or replace function private.sa_sesi_json(s sistemasisten.thl_presensi)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'orang_id', s.orang_id, 'pekerjaan_id', s.pekerjaan_id, 'tanggal', s.tanggal, 'masuk_at', s.masuk_at,
    'jam_masuk', to_char(s.masuk_at at time zone 'Asia/Jakarta', 'HH24:MI'), 'area', s.masuk_area, 'jarak', s.masuk_jarak, 'akurasi', s.masuk_akurasi)
$$;

-- =====================================================================
-- RPC - THL
-- =====================================================================
create or replace function sistemasisten.presensi_datang(p_pekerjaan uuid, p_lokasi jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me   uuid := private.sa_cek_boleh();
  v_hari date := private.sa_hari_ini();
  s      sistemasisten.thl_presensi;
  k      record;
begin
  if not private.sa_anggota_pekerjaan(v_me, p_pekerjaan, true) then
    raise exception 'Anda tidak terdaftar pada pekerjaan THL ini (atau pekerjaannya sudah tidak aktif).' using errcode = '42501';
  end if;
  select * into s from sistemasisten.thl_presensi x where x.orang_id = v_me and x.tanggal = v_hari and x.pulang_at is null and x.logbook_id is null;
  if found then
    raise exception 'Anda sudah presensi datang pukul %. Lakukan presensi pulang dulu.', to_char(s.masuk_at at time zone 'Asia/Jakarta', 'HH24:MI');
  end if;
  select * into k from private.sa_cek_lokasi(p_lokasi);
  begin
    insert into sistemasisten.thl_presensi (orang_id, pekerjaan_id, tanggal, masuk_area, masuk_jarak, masuk_akurasi)
    values (v_me, p_pekerjaan, v_hari, k.area, k.jarak, k.akurasi) returning * into s;
  exception when unique_violation then raise exception 'Anda sudah presensi datang hari ini. Lakukan presensi pulang dulu.';
  end;
  return private.sa_sesi_json(s);
end $$;

create or replace function sistemasisten.presensi_pulang(p_id uuid, p_aktivitas text, p_lokasi jsonb default null, p_pekerjaan uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_akt text := private.sa_teks(p_aktivitas, 3000);
  s     sistemasisten.thl_presensi;
  k     record;
  v_pk  uuid; v_jm time; v_jp time; v_log uuid; v_jam numeric;
begin
  select * into s from sistemasisten.thl_presensi x where x.id = p_id and x.orang_id = v_me for update;
  if not found then raise exception 'Presensi datang tidak ditemukan. Muat ulang halaman ini.'; end if;
  if s.pulang_at is not null or s.logbook_id is not null then raise exception 'Presensi ini sudah ditutup.'; end if;
  if s.tanggal <> private.sa_hari_ini() then
    raise exception 'Presensi pulang tanggal % tidak bisa diisi mundur. Hubungi pemantau THL untuk koreksi.', to_char(s.tanggal, 'DD-MM-YYYY') using hint = 'backdate';
  end if;
  v_pk := coalesce(p_pekerjaan, s.pekerjaan_id);
  if v_pk <> s.pekerjaan_id and not private.sa_anggota_pekerjaan(v_me, v_pk, true) then
    raise exception 'Anda tidak terdaftar pada pekerjaan THL ini.' using errcode = '42501';
  end if;
  if v_akt is null then raise exception 'Aktivitas wajib diisi sebelum presensi pulang.'; end if;
  if length(v_akt) < 10 then raise exception 'Tuliskan aktivitas hari ini dengan jelas (minimal 10 huruf).'; end if;
  v_jm := date_trunc('minute', s.masuk_at at time zone 'Asia/Jakarta')::time;
  v_jp := date_trunc('minute', now() at time zone 'Asia/Jakarta')::time;
  if v_jp <= v_jm then
    raise exception 'Presensi datang Anda baru saja tercatat pukul %. Presensi pulang bisa dilakukan satu menit lagi.', to_char(v_jm, 'HH24:MI');
  end if;
  select * into k from private.sa_cek_lokasi(p_lokasi);
  insert into sistemasisten.thl_logbook (orang_id, pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas, sumber)
  values (v_me, v_pk, s.tanggal, v_jm, v_jp, v_akt, 'presensi') returning id, jumlah_jam into v_log, v_jam;
  update sistemasisten.thl_presensi set pekerjaan_id = v_pk, pulang_at = now(), pulang_area = k.area, pulang_jarak = k.jarak, pulang_akurasi = k.akurasi,
    logbook_id = v_log where id = s.id;
  return jsonb_build_object('logbook_id', v_log, 'jam_masuk', to_char(v_jm, 'HH24:MI'), 'jam_pulang', to_char(v_jp, 'HH24:MI'), 'jumlah_jam', v_jam,
    'area', k.area, 'jarak', k.jarak);
end $$;

-- THL: pekerjaan saya + logbook satu tahun + sesi presensi yang berjalan.
create or replace function sistemasisten.thl_saya(p_tahun int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me   uuid := private.sa_cek_boleh();
  v_hari date := private.sa_hari_ini();
  v_th   int := coalesce(p_tahun, extract(year from v_hari)::int);
begin
  return jsonb_build_object(
    'hari_ini', v_hari, 'sekarang', now(),
    'presensi', private.sa_presensi_json(false),
    'sesi', (select private.sa_sesi_json(s) from sistemasisten.thl_presensi s
             where s.orang_id = v_me and s.tanggal = v_hari and s.pulang_at is null and s.logbook_id is null),
    'tanpa_pulang', coalesce((select jsonb_agg(private.sa_sesi_json(s) order by s.tanggal) from sistemasisten.thl_presensi s
                              where s.orang_id = v_me and s.tanggal < v_hari and s.pulang_at is null and s.logbook_id is null
                                and (extract(year from s.tanggal) = v_th or s.tanggal > v_hari - 60)), '[]'),
    'profil', (select jsonb_build_object('nama', o.nama, 'nama_panggilan', tp.nama_panggilan, 'no_hp', tp.no_hp)
               from core.orang o left join sistemasisten.thl_profil tp on tp.orang_id = o.id where o.id = v_me),
    'pekerjaan', coalesce((select jsonb_agg(private.sa_pekerjaan_json(pk, true) || jsonb_build_object('anggota_saya',
                                    exists (select 1 from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id and a.orang_id = v_me))
                                  order by pk.tahun desc, pk.nama)
                           from sistemasisten.thl_pekerjaan pk
                           where (exists (select 1 from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id and a.orang_id = v_me) and (pk.aktif or pk.tahun = v_th))
                              or exists (select 1 from sistemasisten.thl_logbook l where l.pekerjaan_id = pk.id and l.orang_id = v_me
                                         and extract(year from l.tanggal) = v_th)), '[]'),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'pekerjaan_id', l.pekerjaan_id, 'tanggal', l.tanggal,
                                  'jam_masuk', to_char(l.jam_masuk, 'HH24:MI'), 'jam_pulang', to_char(l.jam_pulang, 'HH24:MI'),
                                  'jumlah_jam', l.jumlah_jam, 'aktivitas', l.aktivitas, 'sumber', l.sumber, 'bisa_ubah', l.tanggal = v_hari,
                                  'dikoreksi', l.dikoreksi_at is not null, 'alasan_koreksi', l.alasan_koreksi) order by l.tanggal, l.jam_masuk)
                         from sistemasisten.thl_logbook l where l.orang_id = v_me and extract(year from l.tanggal) = v_th), '[]'));
end $$;

-- THL hanya bisa memperbaiki aktivitas & pekerjaan logbook HARI INI. Logbook baru hanya lewat presensi datang/pulang.
create or replace function sistemasisten.simpan_logbook_thl(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_akt text := private.sa_teks(p ->> 'aktivitas', 3000);
  l     sistemasisten.thl_logbook;
  v_pk  uuid; v_beda boolean;
begin
  if p_id is null then
    raise exception 'Logbook THL sekarang diisi lewat presensi datang dan presensi pulang. Bila tombolnya belum tampil, tutup lalu buka lagi Sistem Asisten.';
  end if;
  select * into l from sistemasisten.thl_logbook x where x.id = p_id and x.orang_id = v_me for update;
  if not found then raise exception 'Logbook tidak ditemukan.'; end if;
  if l.tanggal <> private.sa_hari_ini() then
    raise exception 'Logbook tanggal % sudah lewat dan tidak bisa diubah lagi.', to_char(l.tanggal, 'DD-MM-YYYY') using hint = 'backdate';
  end if;
  begin
    v_pk := coalesce(nullif(p ->> 'pekerjaan_id', '')::uuid, l.pekerjaan_id);
    v_beda := coalesce(nullif(p ->> 'tanggal', '')::date, l.tanggal) <> l.tanggal
           or coalesce(nullif(p ->> 'jam_masuk', '')::time, l.jam_masuk) <> l.jam_masuk
           or coalesce(nullif(p ->> 'jam_pulang', '')::time, l.jam_pulang) <> l.jam_pulang;
  exception when others then raise exception 'Isian logbook tidak valid.';
  end;
  if v_beda then raise exception 'Tanggal dan jam presensi tidak bisa diubah. Hubungi pemantau THL bila perlu koreksi.'; end if;
  if v_pk <> l.pekerjaan_id and not private.sa_anggota_pekerjaan(v_me, v_pk, true) then
    raise exception 'Anda tidak terdaftar pada pekerjaan THL ini.' using errcode = '42501';
  end if;
  if v_akt is null then raise exception 'Aktivitas wajib diisi.'; end if;
  if length(v_akt) < 10 then raise exception 'Tuliskan aktivitas hari ini dengan jelas (minimal 10 huruf).'; end if;
  update sistemasisten.thl_logbook set pekerjaan_id = v_pk, aktivitas = v_akt where id = l.id;
  return l.id;
end $$;

-- =====================================================================
-- RPC - pemantau THL
-- =====================================================================
create or replace function sistemasisten.hapus_logbook_thl(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then
    raise exception 'Catatan presensi hanya bisa dihapus pemantau THL.' using errcode = '42501';
  end if;
  -- Bukti presensinya ikut dihapus; bila tidak, sesi itu muncul lagi sebagai "lupa presensi pulang".
  delete from sistemasisten.thl_presensi where logbook_id = p_id;
  delete from sistemasisten.thl_logbook where id = p_id;
  if not found then raise exception 'Logbook tidak ditemukan.'; end if;
end $$;

-- Hapus sesi yang belum punya logbook (salah tekan / lupa pulang yang memang tidak perlu dihitung).
create or replace function sistemasisten.hapus_presensi(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_pemantau();
  delete from sistemasisten.thl_presensi where id = p_id and logbook_id is null;
  if not found then raise exception 'Sesi presensi tidak ditemukan.'; end if;
end $$;

-- Koreksi/catat manual. Pilih salah satu:
--   p_logbook  : perbaiki logbook yang sudah ada
--   p_presensi : tutup sesi yang lupa presensi pulang (tanggal mengikuti sesi)
--   keduanya null : catat kehadiran manual (p.orang_id, p.pekerjaan_id, p.tanggal)
-- p = {orang_id, pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas, alasan}; alasan wajib.
create or replace function sistemasisten.koreksi_presensi(p_logbook uuid default null, p_presensi uuid default null, p jsonb default '{}')
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me     uuid := private.sa_cek_pemantau();
  v_alasan text := private.sa_teks(p ->> 'alasan', 300);
  v_akt    text := private.sa_teks(p ->> 'aktivitas', 3000);
  l        sistemasisten.thl_logbook;
  s        sistemasisten.thl_presensi;
  v_orang  uuid; v_pk uuid; v_pk_lama uuid; v_tgl date; v_jm time; v_jp time; v_id uuid;
begin
  if v_alasan is null or length(v_alasan) < 5 then raise exception 'Alasan koreksi wajib diisi (minimal 5 huruf).'; end if;
  begin
    v_orang := nullif(p ->> 'orang_id', '')::uuid; v_pk := nullif(p ->> 'pekerjaan_id', '')::uuid; v_tgl := nullif(p ->> 'tanggal', '')::date;
    v_jm := nullif(p ->> 'jam_masuk', '')::time; v_jp := nullif(p ->> 'jam_pulang', '')::time;
  exception when others then raise exception 'Tanggal, jam, atau pekerjaan tidak valid.';
  end;
  if p_logbook is not null then
    select * into l from sistemasisten.thl_logbook x where x.id = p_logbook for update;
    if not found then raise exception 'Logbook tidak ditemukan.'; end if;
    v_orang := l.orang_id; v_pk_lama := l.pekerjaan_id;
    v_tgl := coalesce(v_tgl, l.tanggal); v_jm := coalesce(v_jm, l.jam_masuk); v_jp := coalesce(v_jp, l.jam_pulang); v_akt := coalesce(v_akt, l.aktivitas);
  elsif p_presensi is not null then
    select * into s from sistemasisten.thl_presensi x where x.id = p_presensi for update;
    if not found then raise exception 'Sesi presensi tidak ditemukan.'; end if;
    if s.pulang_at is not null or s.logbook_id is not null then raise exception 'Presensi ini sudah ditutup.'; end if;
    v_orang := s.orang_id; v_pk_lama := s.pekerjaan_id; v_tgl := s.tanggal;
    v_jm := coalesce(v_jm, date_trunc('minute', s.masuk_at at time zone 'Asia/Jakarta')::time);
  end if;
  v_pk := coalesce(v_pk, v_pk_lama);
  if v_orang is null or v_pk is null then raise exception 'Pilih THL dan pekerjaannya.'; end if;
  if v_pk is distinct from v_pk_lama and not private.sa_anggota_pekerjaan(v_orang, v_pk, false) then
    raise exception 'THL ini tidak terdaftar pada pekerjaan tersebut.';
  end if;
  if v_tgl is null or v_jm is null or v_jp is null then raise exception 'Tanggal, jam datang, dan jam pulang wajib diisi.'; end if;
  if v_tgl > private.sa_hari_ini() then raise exception 'Tanggal belum terjadi.'; end if;
  if v_jp <= v_jm then raise exception 'Jam pulang harus lebih besar dari jam datang.'; end if;
  if v_akt is null then raise exception 'Aktivitas wajib diisi.'; end if;
  if p_logbook is not null then
    update sistemasisten.thl_logbook set pekerjaan_id = v_pk, tanggal = v_tgl, jam_masuk = v_jm, jam_pulang = v_jp, aktivitas = v_akt,
      dikoreksi_oleh = v_me, dikoreksi_at = now(), alasan_koreksi = v_alasan where id = l.id;
    return l.id;
  end if;
  insert into sistemasisten.thl_logbook (orang_id, pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas, sumber, dikoreksi_oleh, dikoreksi_at, alasan_koreksi)
  values (v_orang, v_pk, v_tgl, v_jm, v_jp, v_akt, 'koreksi', v_me, now(), v_alasan) returning id into v_id;
  if p_presensi is not null then
    update sistemasisten.thl_presensi set logbook_id = v_id, pekerjaan_id = v_pk where id = s.id;
  end if;
  return v_id;
end $$;

-- p = {tempat, lat, lng, radius, akurasi, wajib}; yang tidak dikirim tidak berubah.
create or replace function sistemasisten.atur_presensi(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_pemantau();
begin
  begin
    update sistemasisten.pengaturan set
      presensi_tempat  = coalesce(private.sa_teks(p ->> 'tempat', 80), presensi_tempat),
      presensi_lat     = coalesce(nullif(p ->> 'lat', '')::double precision, presensi_lat),
      presensi_lng     = coalesce(nullif(p ->> 'lng', '')::double precision, presensi_lng),
      presensi_radius  = coalesce(nullif(p ->> 'radius', '')::integer, presensi_radius),
      presensi_akurasi = coalesce(nullif(p ->> 'akurasi', '')::integer, presensi_akurasi),
      presensi_wajib   = coalesce(nullif(p ->> 'wajib', '')::boolean, presensi_wajib),
      diubah_oleh = v_me, updated_at = now()
    where id;
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    raise exception 'Pengaturan presensi tidak valid: koordinat harus di Indonesia (lintang, bujur), radius 30-5000 m, batas akurasi 20-1000 m.';
  end;
  return private.sa_presensi_json(true);
end $$;

-- Pemantau THL: semua THL + pekerjaan + logbook satu bulan ('YYYY-MM') + rekap per bulan + bukti presensi + sesi tanpa pulang.
create or replace function sistemasisten.thl_monitor(p_bulan text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_hari date := private.sa_hari_ini();
  v_b    text := coalesce(nullif(p_bulan, ''), to_char(v_hari, 'YYYY-MM'));
  v_dr   date; v_sp date;
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Monitor THL hanya untuk pemantau THL dan admin.' using errcode = '42501'; end if;
  if v_b !~ '^\d{4}-\d{2}$' then raise exception 'Bulan tidak valid.'; end if;
  v_dr := (v_b || '-01')::date; v_sp := (v_dr + interval '1 month')::date;
  return jsonb_build_object('bulan', v_b, 'hari_ini', v_hari, 'sekarang', now(),
    'presensi', private.sa_presensi_json(true),
    'pekerjaan', coalesce((select jsonb_agg(private.sa_pekerjaan_json(pk, false) || jsonb_build_object(
                             'anggota', coalesce((select jsonb_agg(a.orang_id) from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id), '[]'))
                           order by pk.tahun desc, pk.nama) from sistemasisten.thl_pekerjaan pk), '[]'),
    'thl', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'nama', o.nama, 'email', o.email, 'nama_panggilan', tp.nama_panggilan,
                           'no_hp', tp.no_hp, 'aktif', o.aktif,
                           -- tendik/dosen punya presensi sendiri: tidak ditagih "belum presensi" (THL bisa saja masih mahasiswa)
                           'pegawai', exists (select 1 from core.tendik x where x.orang_id = o.id and x.status in ('Aktif', ''))
                                   or exists (select 1 from core.dosen x where x.orang_id = o.id and x.status in ('Aktif', '')),
                           'pekerjaan', coalesce((select jsonb_agg(a.pekerjaan_id) from sistemasisten.thl_anggota a where a.orang_id = o.id), '[]'),
                           'rekap', coalesce((select jsonb_object_agg(x.bln, jsonb_build_object('hari', x.hari, 'jam', x.jam)) from (
                                select to_char(l.tanggal, 'YYYY-MM') bln, count(distinct l.tanggal) hari, sum(l.jumlah_jam) jam
                                from sistemasisten.thl_logbook l where l.orang_id = o.id and extract(year from l.tanggal) = extract(year from v_dr)
                                group by 1) x), '{}'))
                         order by o.nama)
                     from core.orang o left join sistemasisten.thl_profil tp on tp.orang_id = o.id
                     where exists (select 1 from sistemasisten.thl_anggota a where a.orang_id = o.id)
                        or exists (select 1 from sistemasisten.thl_logbook l where l.orang_id = o.id and l.tanggal >= v_dr and l.tanggal < v_sp)
                        or exists (select 1 from sistemasisten.thl_presensi s where s.orang_id = o.id and s.tanggal >= v_dr and s.tanggal < v_sp)), '[]'),
    'terbuka', coalesce((select jsonb_agg(private.sa_sesi_json(s) || jsonb_build_object('hari_ini', s.tanggal = v_hari) order by s.tanggal, s.masuk_at)
                         from sistemasisten.thl_presensi s
                         where s.tanggal >= v_dr and s.tanggal < v_sp and s.pulang_at is null and s.logbook_id is null), '[]'),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'orang_id', l.orang_id, 'pekerjaan_id', l.pekerjaan_id, 'tanggal', l.tanggal,
                               'jam_masuk', to_char(l.jam_masuk, 'HH24:MI'), 'jam_pulang', to_char(l.jam_pulang, 'HH24:MI'),
                               'jumlah_jam', l.jumlah_jam, 'aktivitas', l.aktivitas, 'sumber', l.sumber,
                               'dikoreksi_oleh', k.nama, 'alasan_koreksi', l.alasan_koreksi,
                               'presensi', case when s.id is not null then jsonb_build_object('masuk_area', s.masuk_area, 'masuk_jarak', s.masuk_jarak,
                                  'masuk_akurasi', s.masuk_akurasi, 'pulang_area', s.pulang_area, 'pulang_jarak', s.pulang_jarak, 'pulang_akurasi', s.pulang_akurasi) end)
                               order by l.tanggal, l.jam_masuk)
                         from sistemasisten.thl_logbook l
                         left join sistemasisten.thl_presensi s on s.logbook_id = l.id
                         left join core.orang k on k.id = l.dikoreksi_oleh
                         where l.tanggal >= v_dr and l.tanggal < v_sp), '[]'));
end $$;

create or replace function sistemasisten.hapus_pekerjaan(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_pemantau();
  if exists (select 1 from sistemasisten.thl_logbook where pekerjaan_id = p_id)
     or exists (select 1 from sistemasisten.thl_presensi where pekerjaan_id = p_id) then
    raise exception 'Pekerjaan ini sudah memiliki logbook atau presensi. Nonaktifkan saja (centang "aktif" dimatikan).';
  end if;
  delete from sistemasisten.thl_pekerjaan where id = p_id;
end $$;

-- ---------------------------------------------------------------- hak panggil
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sa\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
revoke all on function sistemasisten.presensi_datang(uuid, jsonb), sistemasisten.presensi_pulang(uuid, text, jsonb, uuid),
  sistemasisten.hapus_presensi(uuid), sistemasisten.koreksi_presensi(uuid, uuid, jsonb), sistemasisten.atur_presensi(jsonb) from public, anon;
grant execute on function sistemasisten.presensi_datang(uuid, jsonb), sistemasisten.presensi_pulang(uuid, text, jsonb, uuid),
  sistemasisten.hapus_presensi(uuid), sistemasisten.koreksi_presensi(uuid, uuid, jsonb), sistemasisten.atur_presensi(jsonb),
  sistemasisten.thl_saya(int), sistemasisten.simpan_logbook_thl(uuid, jsonb), sistemasisten.hapus_logbook_thl(uuid),
  sistemasisten.thl_monitor(text), sistemasisten.hapus_pekerjaan(uuid) to authenticated;

notify pgrst, 'reload schema';

-- Hasil: titik presensi yang berlaku + jumlah THL dan pekerjaan aktif.
select g.presensi_tempat tempat, g.presensi_lat lintang, g.presensi_lng bujur, g.presensi_radius radius_m, g.presensi_akurasi batas_akurasi_m,
       g.presensi_wajib wajib_di_area,
       (select count(*) from sistemasisten.thl_pekerjaan where aktif) pekerjaan_aktif,
       (select count(distinct a.orang_id) from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan pk on pk.id = a.pekerjaan_id where pk.aktif) anggota_aktif,
       (select max(l.tanggal) from sistemasisten.thl_logbook l) logbook_thl_terakhir
from sistemasisten.pengaturan g where g.id;
