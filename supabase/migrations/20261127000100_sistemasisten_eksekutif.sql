-- =====================================================================
-- MyDTGD v2.0 — Sistem Asisten: Dashboard Eksekutif + pemeriksa kedisiplinan logbook
-- Jalankan SETELAH 20261123000400/0500/1000 (sistemasisten) dan 20261122000400 (eksekutif SIPINTAS: core.eksekutif,
-- private.is_eksekutif). Aman dijalankan ulang.
--
-- • Akses: superadmin + pejabat aktif (core.eksekutif, dikelola di Pengguna & Akses → Pejabat) = private.sa_eksekutif().
--   Pejabat tanpa akses Sistem Asisten lain tetap bisa membuka aplikasi (level 'pengguna') untuk dashboard ini.
-- • Masa perkuliahan per periode (kuliah_mulai/kuliah_selesai; bawaan kalender UGM: Gasal 18 Agu – 4 Des,
--   Genap 8 Feb – 4 Jun; bisa diubah) + target pertemuan (bawaan 14) → minggu berjalan & log yang diharapkan.
-- • private.sa_disiplin(pendaftaran, …): pemeriksa pola logbook per asisten (lihat komentar fungsi).
-- • sistemasisten.catatan_disiplin: catatan tindak lanjut pejabat per asisten (dikonfirmasi / wajar / ditindaklanjuti).
-- • RPC: eks_data(periode), eks_logbook(pendaftaran), eks_catat(pendaftaran, status, catatan), atur_masa_kuliah(periode, mulai, selesai).
-- =====================================================================

-- ---------------------------------------------------------------- akses pejabat
create or replace function private.sa_eksekutif()
returns boolean language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null then return false; end if;
  if to_regprocedure('private.is_eksekutif()') is null then return private.is_superadmin(); end if;
  return coalesce(private.is_eksekutif(), false);
end $$;

create or replace function private.sa_jabatan()
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sa_eksekutif() then return null; end if;
  if to_regprocedure('private.jabatan_eksekutif()') is null then return 'Superadmin'; end if;
  return private.jabatan_eksekutif();
end $$;

create or replace function private.sa_level()
returns text language plpgsql stable security definer set search_path = '' as $$
declare v text := private.level_akses('sistemasisten');
begin
  if v is not null then return v; end if;
  if private.orang_saya() is not null and (private.sa_anggota_thl(private.orang_saya()) or private.sa_eksekutif()) then
    -- akses dicabut eksplisit tetap menang
    if exists (select 1 from core.akses a where a.orang_id = private.orang_saya() and a.aplikasi_id = 'sistemasisten' and a.level = 'cabut') then
      return null;
    end if;
    return 'pengguna';
  end if;
  return null;
end $$;

create or replace function private.sa_cek_eksekutif()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sa_eksekutif() then
    raise exception 'Dashboard Eksekutif hanya untuk superadmin dan pejabat departemen.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

-- ---------------------------------------------------------------- masa perkuliahan & target
alter table sistemasisten.periode add column if not exists kuliah_mulai date;
alter table sistemasisten.periode add column if not exists kuliah_selesai date;
alter table sistemasisten.periode drop constraint if exists periode_masa_kuliah_check;
alter table sistemasisten.periode add constraint periode_masa_kuliah_check
  check ((kuliah_mulai is null) = (kuliah_selesai is null) and (kuliah_selesai is null or kuliah_selesai between kuliah_mulai + 27 and kuliah_mulai + 210));
comment on column sistemasisten.periode.kuliah_mulai is 'Awal perkuliahan (minggu 1). Bawaan kalender UGM; ubah lewat atur_masa_kuliah. Dasar minggu berjalan & pemeriksa logbook.';

alter table sistemasisten.pengaturan add column if not exists target_pertemuan smallint not null default 14;
alter table sistemasisten.pengaturan drop constraint if exists pengaturan_target_pertemuan_check;
alter table sistemasisten.pengaturan add constraint pengaturan_target_pertemuan_check check (target_pertemuan between 1 and 30);
comment on column sistemasisten.pengaturan.target_pertemuan is 'Jumlah pertemuan (log) minimal per asisten dalam satu semester (bawaan 14).';

-- Bawaan masa kuliah dari nama periode (Kalender Akademik UGM 2026/2027: Gasal 18 Agu – 4 Des, Genap 8 Feb – 4 Jun).
create or replace function private.sa_masa_bawaan(p_nama text, out mulai date, out selesai date)
language plpgsql immutable set search_path = '' as $$
declare a int := 2000 + substring(p_nama from 7 for 2)::int;
begin
  if p_nama like 'Gasal%' then mulai := make_date(a, 8, 18); selesai := make_date(a, 12, 4);
  else mulai := make_date(a + 1, 2, 8); selesai := make_date(a + 1, 6, 4);
  end if;
end $$;

create or replace function private.sa_periode_masa()
returns trigger language plpgsql set search_path = '' as $$
declare b record;
begin
  if new.kuliah_mulai is null then
    b := private.sa_masa_bawaan(new.nama);
    new.kuliah_mulai := b.mulai; new.kuliah_selesai := b.selesai;
  end if;
  return new;
end $$;
drop trigger if exists trg_masa on sistemasisten.periode;
create trigger trg_masa before insert on sistemasisten.periode for each row execute function private.sa_periode_masa();

update sistemasisten.periode set kuliah_mulai = (private.sa_masa_bawaan(nama)).mulai, kuliah_selesai = (private.sa_masa_bawaan(nama)).selesai
where kuliah_mulai is null;
-- Genap 25/26: perkuliahan UGM dimulai 9 Feb 2026
update sistemasisten.periode set kuliah_mulai = date '2026-02-09', kuliah_selesai = date '2026-06-05'
where nama = 'Genap 25/26' and kuliah_mulai = date '2026-02-08' and kuliah_selesai = date '2026-06-04';

-- ---------------------------------------------------------------- catatan tindak lanjut pejabat
create table if not exists sistemasisten.catatan_disiplin (
  pendaftaran_id  uuid primary key references sistemasisten.pendaftaran(id) on delete cascade,
  status          text not null check (status in ('dikonfirmasi','wajar','ditindaklanjuti')),
  catatan         text check (length(catatan) <= 1000),
  dibuat_oleh     uuid references core.orang(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
comment on table sistemasisten.catatan_disiplin is 'Catatan pejabat atas hasil pemeriksa logbook: dikonfirmasi tidak disiplin / sudah dicek & wajar / sudah ditindaklanjuti.';
alter table sistemasisten.catatan_disiplin enable row level security;
revoke all on sistemasisten.catatan_disiplin from public, anon, authenticated;
drop trigger if exists trg_upd on sistemasisten.catatan_disiplin;
create trigger trg_upd before update on sistemasisten.catatan_disiplin for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sistemasisten.catatan_disiplin;
create trigger trg_audit after insert or update or delete on sistemasisten.catatan_disiplin for each row execute function private.catat_audit('pendaftaran_id');

-- ---------------------------------------------------------------- pemeriksa logbook
-- Waktu pengisian diketahui untuk log dari sistem baru, dan untuk log impor yang Log-ID-nya memuat cap waktu 13 digit.
create or replace function private.sa_log_tahu(p sistemasisten.logbook)
returns boolean language sql immutable set search_path = '' as $$
  select p.sumber <> 'impor' or coalesce(p.log_lama, '') ~ '[0-9]{13}(#[0-9]+)?$'
$$;

create or replace function private.sa_hari_dow(p_hari text)
returns int language sql immutable set search_path = '' as $$
  select case p_hari when 'Minggu' then 0 when 'Senin' then 1 when 'Selasa' then 2 when 'Rabu' then 3
                     when 'Kamis' then 4 when 'Jumat' then 5 when 'Sabtu' then 6 end
$$;

-- Satu asisten (pendaftaran diterima). Mengembalikan jsonb: angka pola + daftar temuan {kode, label, detail, bobot}
-- + skor + status (belum | wajar | perlu_dicek | mencurigakan) + kelengkapan (sesuai | kurang | sangat_kurang | belum_waktunya).
-- Aturan (Praktikum = kelas Asisten Praktikum; Tutor lebih longgar):
--   tanggal_sama      ≥2 log pada satu tanggal (Tutor ≥3). Bobot 3 bila ≥3 (Tutor ≥4), selain itu 2.
--   diisi_sekaligus   ≥3 log diisi pada hari yang sama. Bobot 3 bila ≥4 atau ≥ separuh log, selain itu 2.
--   diisi_terlambat   diisi > 7 hari setelah tanggal pertemuan (data sistem lama). Bobot 3 bila ≥3 log atau ≥30%, selain itu 1.
--   diisi_di_muka     tanggal pertemuan ≥ 2 hari SETELAH diisi (mengisi pertemuan yang belum terjadi). Bobot 2 bila ≥2, selain itu 1.
--   menumpuk_akhir    ≥60% log (min. 4) diisi pada 4 minggu terakhir perkuliahan. Bobot 3.
--   jarak_rapat       Praktikum: ≥2 pasang pertemuan berjarak 1–3 hari. Bobot 1 (≥4 pasang: 2).
--   luar_jadwal       Praktikum: ≥ separuh log (min. 3) bukan pada hari jadwal kelas. Bobot 1.
--   jeda_panjang      tidak ada log > 21 hari di tengah perkuliahan (atau sejak log terakhir). Bobot 1.
--   isian_berulang    materi sama dipakai ≥2 kali lagi, atau satu tautan dokumentasi untuk ≥3 log. Bobot 1.
-- Skor ≥3 → mencurigakan; 1–2 → perlu dicek; 0 → wajar; tanpa log → belum.
create or replace function private.sa_disiplin(p_pendaftaran uuid, p_mulai date, p_selesai date, p_hari_ini date, p_target int)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_prak boolean; v_dow int;
  v_n int := 0; v_hari int := 0; v_minggu int := 0; v_tahu int := 0;
  v_tgl_maks int := 0; v_tgl_maks_d date; v_isi_maks int := 0; v_isi_maks_d date;
  v_terlambat int := 0; v_dimuka int := 0; v_rapat int := 0; v_luar int := 0; v_akhir int := 0;
  v_jeda int := 0; v_ganda int := 0; v_link int := 0;
  v_pertama date; v_terakhir date; v_diisi_terakhir date;
  v_mg_total int; v_mg_jalan int; v_harapan int; v_lengkap text;
  v_temuan jsonb := '[]'; v_skor int := 0; v_status text; b int;
  v_akhir_mulai date := p_selesai - 27;
begin
  select k.kebutuhan = 'Asisten Praktikum', private.sa_hari_dow(k.hari) into v_prak, v_dow
  from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where d.id = p_pendaftaran;

  with l as (
    select x.tanggal, x.materi, x.link_dokumentasi, (x.created_at at time zone 'Asia/Jakarta')::date diisi, private.sa_log_tahu(x) tahu
    from sistemasisten.logbook x where x.pendaftaran_id = p_pendaftaran)
  select count(*), count(distinct tanggal),
         count(distinct case when tanggal between p_mulai and p_selesai then (tanggal - p_mulai) / 7 end),
         count(*) filter (where tahu),
         count(*) filter (where tahu and diisi - tanggal > 7),
         count(*) filter (where tahu and tanggal - diisi >= 2),
         count(*) filter (where v_prak and v_dow is not null and extract(dow from tanggal)::int <> v_dow),
         count(*) filter (where tahu and diisi >= v_akhir_mulai),
         count(*) - count(distinct lower(regexp_replace(btrim(materi), '\s+', ' ', 'g'))),
         min(tanggal), max(tanggal), max(diisi) filter (where tahu)
    into v_n, v_hari, v_minggu, v_tahu, v_terlambat, v_dimuka, v_luar, v_akhir, v_ganda, v_pertama, v_terakhir, v_diisi_terakhir
  from l;

  select x.tanggal, count(*) into v_tgl_maks_d, v_tgl_maks from sistemasisten.logbook x
  where x.pendaftaran_id = p_pendaftaran group by x.tanggal order by count(*) desc, x.tanggal limit 1;
  select (x.created_at at time zone 'Asia/Jakarta')::date, count(*) into v_isi_maks_d, v_isi_maks from sistemasisten.logbook x
  where x.pendaftaran_id = p_pendaftaran and private.sa_log_tahu(x) group by 1 order by count(*) desc, 1 limit 1;
  select coalesce(max(c), 0) into v_link from (select count(*) c from sistemasisten.logbook x
    where x.pendaftaran_id = p_pendaftaran and x.link_dokumentasi is not null group by x.link_dokumentasi) z;
  -- jarak antar tanggal berurutan (tanggal berbeda)
  with t as (select distinct x.tanggal from sistemasisten.logbook x where x.pendaftaran_id = p_pendaftaran),
       g as (select tanggal - lag(tanggal) over (order by tanggal) gap from t)
  select count(*) filter (where gap between 1 and 3), coalesce(max(gap), 0) into v_rapat, v_jeda from g;
  if v_terakhir is not null and least(p_hari_ini, p_selesai) - v_terakhir > v_jeda and p_hari_ini > p_mulai + 28 then
    v_jeda := least(p_hari_ini, p_selesai) - v_terakhir;
  end if;
  v_tgl_maks := coalesce(v_tgl_maks, 0); v_isi_maks := coalesce(v_isi_maks, 0);

  -- kelengkapan
  v_mg_total := greatest(1, ceil((p_selesai - p_mulai + 1) / 7.0)::int);
  v_mg_jalan := case when p_hari_ini < p_mulai then 0 else least(v_mg_total, (least(p_hari_ini, p_selesai) - p_mulai) / 7 + 1) end;
  v_harapan := case when p_hari_ini > p_selesai then p_target else floor(p_target * v_mg_jalan / v_mg_total::numeric)::int end;
  v_lengkap := case when v_harapan = 0 then 'belum_waktunya' when v_n >= v_harapan then 'sesuai'
                    when v_n * 2 >= v_harapan then 'kurang' else 'sangat_kurang' end;

  -- temuan
  if v_tgl_maks >= (case when v_prak then 2 else 3 end) then
    b := case when v_tgl_maks >= (case when v_prak then 3 else 4 end) then 3 else 2 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'tanggal_sama', 'bobot', b, 'label', 'Banyak log pada tanggal yang sama',
      'detail', format('%s log bertanggal %s', v_tgl_maks, to_char(v_tgl_maks_d, 'DD-MM-YYYY')));
    v_skor := v_skor + b;
  end if;
  if v_isi_maks >= 3 then
    b := case when v_isi_maks >= 4 or v_isi_maks * 2 >= v_tahu then 3 else 2 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'diisi_sekaligus', 'bobot', b, 'label', 'Banyak log diisi sekaligus',
      'detail', format('%s log diisi pada %s', v_isi_maks, to_char(v_isi_maks_d, 'DD-MM-YYYY')));
    v_skor := v_skor + b;
  end if;
  if v_terlambat >= 1 then
    b := case when v_terlambat >= 3 or v_terlambat * 10 >= v_tahu * 3 then 3 else 1 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'diisi_terlambat', 'bobot', b, 'label', 'Diisi jauh setelah pertemuan',
      'detail', format('%s log diisi lebih dari 7 hari setelah tanggal pertemuan', v_terlambat));
    v_skor := v_skor + b;
  end if;
  if v_dimuka >= 1 then
    b := case when v_dimuka >= 2 then 2 else 1 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'diisi_di_muka', 'bobot', b, 'label', 'Diisi sebelum pertemuan terjadi',
      'detail', format('%s log bertanggal ≥ 2 hari setelah waktu pengisian', v_dimuka));
    v_skor := v_skor + b;
  end if;
  if p_hari_ini >= v_akhir_mulai and v_tahu >= 4 and v_akhir * 10 >= v_tahu * 6 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'menumpuk_akhir', 'bobot', 3, 'label', 'Diisi menumpuk di minggu-minggu akhir',
      'detail', format('%s dari %s log diisi sejak %s (4 minggu terakhir perkuliahan)', v_akhir, v_tahu, to_char(v_akhir_mulai, 'DD-MM-YYYY')));
    v_skor := v_skor + 3;
  end if;
  if v_prak and v_rapat >= 2 then
    b := case when v_rapat >= 4 then 2 else 1 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'jarak_rapat', 'bobot', b, 'label', 'Jarak antar-praktikum terlalu rapat',
      'detail', format('%s pasang pertemuan hanya berjarak 1–3 hari (praktikum biasanya mingguan)', v_rapat));
    v_skor := v_skor + b;
  end if;
  if v_prak and v_dow is not null and v_n >= 3 and v_luar * 2 >= v_n then
    v_temuan := v_temuan || jsonb_build_object('kode', 'luar_jadwal', 'bobot', 1, 'label', 'Tidak sesuai hari jadwal praktikum',
      'detail', format('%s dari %s log bukan pada hari jadwal kelas', v_luar, v_n));
    v_skor := v_skor + 1;
  end if;
  if v_n > 0 and v_jeda > 21 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'jeda_panjang', 'bobot', 1, 'label', 'Jeda panjang tanpa log',
      'detail', format('Jeda terpanjang %s hari tanpa pertemuan tercatat', v_jeda));
    v_skor := v_skor + 1;
  end if;
  if v_ganda >= 2 or v_link >= 3 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'isian_berulang', 'bobot', 1, 'label', 'Isian berulang',
      'detail', concat_ws('; ', case when v_ganda >= 2 then format('%s log memakai materi yang sama', v_ganda) end,
                               case when v_link >= 3 then format('satu tautan dokumentasi dipakai %s log', v_link) end));
    v_skor := v_skor + 1;
  end if;
  v_status := case when v_n = 0 then 'belum' when v_skor >= 3 then 'mencurigakan' when v_skor >= 1 then 'perlu_dicek' else 'wajar' end;

  return jsonb_build_object(
    'jumlah_log', v_n, 'hari_berbeda', v_hari, 'minggu_tercakup', v_minggu, 'waktu_isi_diketahui', v_tahu,
    'tanggal_maks', v_tgl_maks, 'diisi_maks', v_isi_maks, 'terlambat', v_terlambat, 'di_muka', v_dimuka, 'jarak_rapat', v_rapat,
    'luar_jadwal', v_luar, 'diisi_akhir', v_akhir, 'jeda_maks', v_jeda, 'log_pertama', v_pertama, 'log_terakhir', v_terakhir,
    'diisi_terakhir', v_diisi_terakhir, 'harapan', v_harapan, 'kelengkapan', v_lengkap,
    'temuan', v_temuan, 'skor', v_skor, 'status', v_status);
end $$;

-- Konteks periode: masa kuliah, minggu berjalan, target.
create or replace function private.sa_konteks_periode(p_periode uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with p as (
    select x.*, coalesce(x.kuliah_mulai, (private.sa_masa_bawaan(x.nama)).mulai) m, coalesce(x.kuliah_selesai, (private.sa_masa_bawaan(x.nama)).selesai) s
    from sistemasisten.periode x where x.id = p_periode)
  select jsonb_build_object('id', p.id, 'nama', p.nama, 'aktif', p.aktif, 'pendaftaran', p.pendaftaran,
    'kuliah_mulai', p.m, 'kuliah_selesai', p.s, 'hari_ini', private.sa_hari_ini(),
    'minggu_total', greatest(1, ceil((p.s - p.m + 1) / 7.0)::int),
    'minggu_berjalan', case when private.sa_hari_ini() < p.m then 0
                            else least(greatest(1, ceil((p.s - p.m + 1) / 7.0)::int), (least(private.sa_hari_ini(), p.s) - p.m) / 7 + 1) end,
    'selesai', private.sa_hari_ini() > p.s,
    'target', (select g.target_pertemuan from sistemasisten.pengaturan g where g.id))
  from p
$$;

-- ---------------------------------------------------------------- RPC dashboard
create or replace function sistemasisten.eks_data(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_p   uuid := coalesce(p_periode, private.sa_periode_aktif(), (select id from sistemasisten.periode order by urutan desc limit 1));
  v_ctx jsonb;
  v_m date; v_s date; v_hi date := private.sa_hari_ini(); v_t int; v_mg int;
begin
  perform private.sa_cek_eksekutif();
  if v_p is null then return jsonb_build_object('periode', null, 'daftar_periode', '[]'::jsonb); end if;
  v_ctx := private.sa_konteks_periode(v_p);
  v_m := (v_ctx ->> 'kuliah_mulai')::date; v_s := (v_ctx ->> 'kuliah_selesai')::date; v_t := (v_ctx ->> 'target')::int;
  v_mg := (v_ctx ->> 'minggu_total')::int;
  return jsonb_build_object(
    'periode', v_ctx,
    'daftar_periode', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nama', p.nama, 'aktif', p.aktif) order by p.urutan desc)
                                from sistemasisten.periode p), '[]'),
    'kelas', coalesce((select jsonb_agg(jsonb_build_object(
        'id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'status', k.status,
        'kuota_asisten', k.kuota_asisten, 'hari', k.hari,
        'dosen', (select string_agg(coalesce(dd.kode_dosen, o.nama), ', ' order by kd.urutan) from sistemasisten.kelas_dosen kd
                  join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id where kd.kelas_id = k.id),
        'diterima', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'diterima'),
        'ditolak', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'ditolak'),
        'ditolak_otomatis', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'ditolak' and d.alasan like 'Otomatis%'),
        'menunggu', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'menunggu'))
        order by k.nama_mk, k.kelas)
      from sistemasisten.kelas k where k.periode_id = v_p), '[]'),
    'pendaftar_unik', (select count(distinct d.orang_id) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = v_p),
    'diterima_unik', (select count(distinct d.orang_id) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
                      where k.periode_id = v_p and d.status = 'diterima'),
    'asisten', coalesce((select jsonb_agg(x.j order by (x.j ->> 'skor')::int desc, x.j ->> 'nama') from (
        select jsonb_build_object('pendaftaran_id', d.id, 'nama', o.nama, 'email', o.email, 'nim', m.nim, 'angkatan', m.angkatan,
          'kelas_id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'hari', k.hari,
          'catatan', (select jsonb_build_object('status', c.status, 'catatan', c.catatan, 'updated_at', c.updated_at,
                                                'oleh', (select z.nama from core.orang z where z.id = c.dibuat_oleh))
                      from sistemasisten.catatan_disiplin c where c.pendaftaran_id = d.id))
          || private.sa_disiplin(d.id, v_m, v_s, v_hi, v_t) j
        from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
        join core.orang o on o.id = d.orang_id left join core.mahasiswa m on m.orang_id = o.id
        where k.periode_id = v_p and d.status = 'diterima') x), '[]'),
    -- jumlah log per minggu perkuliahan: menurut tanggal pertemuan vs menurut tanggal diisi (0 = sebelum minggu 1, total+1 = sesudah)
    'mingguan', coalesce((select jsonb_agg(jsonb_build_object('minggu', w.mg, 'kegiatan', w.keg, 'diisi', w.isi) order by w.mg) from (
        select g.mg,
               count(*) filter (where least(v_mg + 1, greatest(0, floor((l.tanggal - v_m) / 7.0)::int + 1)) = g.mg) keg,
               count(*) filter (where private.sa_log_tahu(l)
                                  and least(v_mg + 1, greatest(0, floor((((l.created_at at time zone 'Asia/Jakarta')::date) - v_m) / 7.0)::int + 1)) = g.mg) isi
        from generate_series(0, v_mg + 1) g(mg)
        cross join sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id
        join sistemasisten.kelas k on k.id = d.kelas_id
        where k.periode_id = v_p and d.status = 'diterima'
        group by g.mg) w), '[]'),
    'tren', coalesce((select jsonb_agg(t.j order by t.u) from (
        select p.urutan u, jsonb_build_object('nama', p.nama, 'kelas', (select count(*) from sistemasisten.kelas k where k.periode_id = p.id),
          'kuota', (select coalesce(sum(k.kuota_asisten), 0) from sistemasisten.kelas k where k.periode_id = p.id),
          'pendaftar', (select count(distinct d.orang_id) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = p.id),
          'diterima', (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = p.id and d.status = 'diterima'),
          'logbook', (select count(*) from sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id
                      join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = p.id and d.status = 'diterima')) j
        from sistemasisten.periode p) t), '[]'));
end $$;

-- Rincian logbook satu asisten + penanda per log (untuk dialog di dashboard).
create or replace function sistemasisten.eks_logbook(p_pendaftaran uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d sistemasisten.pendaftaran; v_ctx jsonb; v_prak boolean; v_dow int;
begin
  perform private.sa_cek_eksekutif();
  select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  if not found then raise exception 'Data asisten tidak ditemukan.'; end if;
  v_ctx := private.sa_konteks_periode((select k.periode_id from sistemasisten.kelas k where k.id = d.kelas_id));
  select k.kebutuhan = 'Asisten Praktikum', private.sa_hari_dow(k.hari) into v_prak, v_dow from sistemasisten.kelas k where k.id = d.kelas_id;
  return jsonb_build_object(
    'asisten', (select jsonb_build_object('nama', o.nama, 'nim', m.nim, 'email', o.email) from core.orang o
                left join core.mahasiswa m on m.orang_id = o.id where o.id = d.orang_id),
    'kelas', (select jsonb_build_object('kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'hari', k.hari,
                                        'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
                                        'dosen', (select string_agg(coalesce(dd.kode_dosen, o.nama), ', ' order by kd.urutan) from sistemasisten.kelas_dosen kd
                                                  join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id where kd.kelas_id = k.id))
              from sistemasisten.kelas k where k.id = d.kelas_id),
    'periode', v_ctx,
    'hasil', private.sa_disiplin(d.id, (v_ctx ->> 'kuliah_mulai')::date, (v_ctx ->> 'kuliah_selesai')::date, private.sa_hari_ini(), (v_ctx ->> 'target')::int),
    'catatan', (select jsonb_build_object('status', c.status, 'catatan', c.catatan, 'updated_at', c.updated_at,
                                          'oleh', (select z.nama from core.orang z where z.id = c.dibuat_oleh))
                from sistemasisten.catatan_disiplin c where c.pendaftaran_id = d.id),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'tanggal', x.tanggal, 'minggu_ke', x.minggu_ke, 'jam_mulai', to_char(x.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(x.jam_selesai, 'HH24:MI'),
        'materi', x.materi, 'jenis', x.jenis, 'jumlah_hadir', x.jumlah_hadir, 'link_dokumentasi', x.link_dokumentasi,
        'catatan_dosen', x.catatan_dosen, 'sumber', x.sumber,
        'diisi', case when x.tahu then x.created_at end, 'minggu_kuliah', floor((x.tanggal - (v_ctx ->> 'kuliah_mulai')::date) / 7.0)::int + 1,
        'tanda', array_remove(array[
          case when x.n_tgl >= case when v_prak then 2 else 3 end then 'tanggal_sama' end,
          case when x.tahu and x.n_isi >= 3 then 'diisi_sekaligus' end,
          case when x.tahu and x.isi - x.tanggal > 7 then 'diisi_terlambat' end,
          case when x.tahu and x.tanggal - x.isi >= 2 then 'diisi_di_muka' end,
          case when v_prak and v_dow is not null and extract(dow from x.tanggal)::int <> v_dow then 'luar_jadwal' end], null))
        order by x.tanggal, x.jam_mulai, x.created_at)
      from (select l.*, private.sa_log_tahu(l) tahu, (l.created_at at time zone 'Asia/Jakarta')::date isi,
                   count(*) over (partition by l.tanggal) n_tgl,
                   count(*) over (partition by private.sa_log_tahu(l), (l.created_at at time zone 'Asia/Jakarta')::date) n_isi
            from sistemasisten.logbook l where l.pendaftaran_id = d.id) x), '[]'));
end $$;

create or replace function sistemasisten.eks_catat(p_pendaftaran uuid, p_status text, p_catatan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_eksekutif();
begin
  if not exists (select 1 from sistemasisten.pendaftaran where id = p_pendaftaran and status = 'diterima') then
    raise exception 'Asisten tidak ditemukan.';
  end if;
  if nullif(p_status, '') is null then
    delete from sistemasisten.catatan_disiplin where pendaftaran_id = p_pendaftaran;
    return null;
  end if;
  if p_status not in ('dikonfirmasi','wajar','ditindaklanjuti') then raise exception 'Status catatan tidak dikenal.'; end if;
  insert into sistemasisten.catatan_disiplin (pendaftaran_id, status, catatan, dibuat_oleh)
  values (p_pendaftaran, p_status, private.sa_teks(p_catatan, 1000), v_me)
  on conflict (pendaftaran_id) do update set status = excluded.status, catatan = excluded.catatan, dibuat_oleh = excluded.dibuat_oleh;
  return (select jsonb_build_object('status', c.status, 'catatan', c.catatan, 'updated_at', c.updated_at,
                                    'oleh', (select z.nama from core.orang z where z.id = c.dibuat_oleh))
          from sistemasisten.catatan_disiplin c where c.pendaftaran_id = p_pendaftaran);
end $$;

-- Masa perkuliahan periode: admin Sistem Asisten atau pejabat.
create or replace function sistemasisten.atur_masa_kuliah(p_periode uuid, p_mulai date, p_selesai date)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_boleh();
  if not (private.sa_admin() or private.sa_eksekutif()) then
    raise exception 'Hanya admin Sistem Asisten atau pejabat yang dapat mengubah masa perkuliahan.' using errcode = '42501';
  end if;
  if p_mulai is null or p_selesai is null then raise exception 'Tanggal awal dan akhir perkuliahan wajib diisi.'; end if;
  if p_selesai < p_mulai + 27 or p_selesai > p_mulai + 210 then
    raise exception 'Masa perkuliahan harus 4–30 minggu (akhir setelah awal).';
  end if;
  update sistemasisten.periode set kuliah_mulai = p_mulai, kuliah_selesai = p_selesai where id = p_periode;
  if not found then raise exception 'Periode tidak ditemukan.'; end if;
  return private.sa_konteks_periode(p_periode);
end $$;

-- ---------------------------------------------------------------- saya / referensi / pengaturan (+ pejabat, masa kuliah, target)
create or replace function sistemasisten.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null then return null; end if;
  v_lvl := private.sa_level();
  if v_lvl is null then return null; end if;
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'level', v_lvl, 'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'eksekutif', private.sa_eksekutif(), 'jabatan', private.sa_jabatan(),
      'dosen', d.orang_id is not null and d.status in ('Aktif',''), 'kode_dosen', d.kode_dosen,
      'mahasiswa', case when m.orang_id is not null and m.status in ('Aktif','') then jsonb_build_object('nim', m.nim, 'angkatan', m.angkatan, 'jenjang', m.jenjang) end,
      'thl', private.sa_thl(), 'tim_media', private.sa_tim_media(), 'pemantau_thl', private.sa_pemantau_thl(),
      'media', private.sa_media(),
      'periode', (select jsonb_build_object('id', p.id, 'nama', p.nama, 'pendaftaran', p.pendaftaran, 'dibuka_at', p.dibuka_at, 'ditutup_at', p.ditutup_at)
                  from sistemasisten.periode p where p.aktif),
      'status_mhs', case when m.orang_id is not null then private.sa_status_mhs(o.id) end,
      'hari_ini', private.sa_hari_ini())
    from core.orang o
    left join core.dosen d on d.orang_id = o.id
    left join core.mahasiswa m on m.orang_id = o.id
    where o.id = v_id);
end $$;

create or replace function sistemasisten.referensi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g sistemasisten.pengaturan;
begin
  perform private.sa_cek_boleh();
  select * into g from sistemasisten.pengaturan where id;
  return jsonb_build_object(
    'periode', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nama', p.nama, 'aktif', p.aktif, 'pendaftaran', p.pendaftaran,
                                  'dibuka_at', p.dibuka_at, 'ditutup_at', p.ditutup_at, 'kuliah_mulai', p.kuliah_mulai, 'kuliah_selesai', p.kuliah_selesai)
                                  order by p.urutan desc) from sistemasisten.periode p), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'nama_pendek', o.nama)
                                order by o.nama)
                       from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status in ('Aktif','')), '[]'),
    'mata_kuliah', coalesce((select jsonb_agg(jsonb_build_object('kode', mk.kode, 'nama', mk.nama, 'sks', mk.sks, 'semester', mk.semester) order by mk.kode)
                             from sistemasisten.mata_kuliah mk), '[]'),
    'pengaturan', jsonb_build_object('maks_mk', g.maks_mk, 'grup_wa_url', g.grup_wa_url,
                                     'ketentuan_url', g.ketentuan_url, 'target_media_bulan', g.target_media_bulan,
                                     'target_media_tahun', g.target_media_tahun, 'target_pertemuan', g.target_pertemuan, 'updated_at', g.updated_at));
end $$;

create or replace function sistemasisten.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v sistemasisten.pengaturan; v_me uuid := private.sa_cek_admin('mengubah pengaturan');
begin
  begin
    update sistemasisten.pengaturan set
      maks_mk = coalesce(nullif(p ->> 'maks_mk', '')::smallint, maks_mk),
      grup_wa_url = case when p ? 'grup_wa_url' then private.sa_url(p ->> 'grup_wa_url', 'Tautan grup WhatsApp') else grup_wa_url end,
      ketentuan_url = case when p ? 'ketentuan_url' then private.sa_url(p ->> 'ketentuan_url', 'Tautan ketentuan asisten') else ketentuan_url end,
      target_media_bulan = coalesce(nullif(p ->> 'target_media_bulan', '')::smallint, target_media_bulan),
      target_media_tahun = coalesce(nullif(p ->> 'target_media_tahun', '')::smallint, target_media_tahun),
      target_pertemuan = coalesce(nullif(p ->> 'target_pertemuan', '')::smallint, target_pertemuan),
      diubah_oleh = v_me, updated_at = now()
    where id returning * into v;
  exception when check_violation then
    raise exception 'Pengaturan tidak valid (maks. MK 1–5, target pertemuan 1–30, tautan https://).';
  end;
  return to_jsonb(v);
end $$;

-- ---------------------------------------------------------------- hak eksekusi
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sa\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
revoke all on function sistemasisten.eks_data(uuid), sistemasisten.eks_logbook(uuid), sistemasisten.eks_catat(uuid, text, text),
  sistemasisten.atur_masa_kuliah(uuid, date, date), sistemasisten.saya(), sistemasisten.referensi(), sistemasisten.simpan_pengaturan(jsonb)
  from public, anon;
grant execute on function sistemasisten.eks_data(uuid), sistemasisten.eks_logbook(uuid), sistemasisten.eks_catat(uuid, text, text),
  sistemasisten.atur_masa_kuliah(uuid, date, date), sistemasisten.saya(), sistemasisten.referensi(), sistemasisten.simpan_pengaturan(jsonb)
  to authenticated;
grant execute on all functions in schema sistemasisten to service_role;

notify pgrst, 'reload schema';

select nama, kuliah_mulai, kuliah_selesai from sistemasisten.periode order by urutan desc;
