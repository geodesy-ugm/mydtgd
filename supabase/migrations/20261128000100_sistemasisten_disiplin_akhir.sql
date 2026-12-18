-- =====================================================================
-- MyDTGD v2.0 — Sistem Asisten: aturan pemeriksa logbook dilonggarkan (masukan Sekprodi S1, 28 Nov 2026)
-- Jalankan SETELAH 20261127000100_sistemasisten_eksekutif.sql. Aman dijalankan ulang.
--
-- Kalender perkuliahan: 16 minggu = minggu 1–7 kuliah, 8–9 UTS, 10–16 kuliah (14 pertemuan), lalu UAS.
-- • Menumpuk di TENGAH semester (mis. pertemuan 3–5 diisi di minggu ke-5) DIPERBOLEHKAN → hanya catatan (bobot 0).
-- • Pelanggaran utama = MENUMPUK DI AKHIR SEMESTER: log susulan yang diisi pada 2 minggu kuliah terakhir
--   (minggu 15–16 = pertemuan 13–14) atau sesudahnya (UAS). Jendela & minggu UTS diatur di pengaturan.
-- • Ukuran baru "tertib tiap pekan": dari minggu kuliah yang sudah lewat (tanpa UTS), berapa yang punya log
--   yang diisi pada pekan itu (paling lambat 2 hari setelah pekan berakhir; log yang diisi sebelum pekannya tidak dihitung).
--   ≥80% tertib, 50–79% cukup, <50% kurang.
-- • Harapan jumlah log = jumlah minggu kuliah (tanpa UTS) yang sudah lewat, maks. target; sesudah kuliah = target.
-- • Jarak rapat, luar jadwal, jeda panjang → catatan saja (bobot 0). Diisi di muka & isian berulang tetap dinilai.
-- =====================================================================

alter table sistemasisten.pengaturan add column if not exists minggu_uts smallint[] not null default '{8,9}';
alter table sistemasisten.pengaturan add column if not exists minggu_akhir smallint not null default 2;
alter table sistemasisten.pengaturan drop constraint if exists pengaturan_minggu_akhir_check;
alter table sistemasisten.pengaturan add constraint pengaturan_minggu_akhir_check check (minggu_akhir between 1 and 6);
alter table sistemasisten.pengaturan drop constraint if exists pengaturan_minggu_uts_check;
alter table sistemasisten.pengaturan add constraint pengaturan_minggu_uts_check
  check (cardinality(minggu_uts) <= 4 and 1 <= all (minggu_uts) and 30 >= all (minggu_uts));
comment on column sistemasisten.pengaturan.minggu_uts is 'Minggu masa kuliah yang dipakai UTS (tanpa pertemuan). Bawaan {8,9}.';
comment on column sistemasisten.pengaturan.minggu_akhir is 'Jumlah minggu kuliah terakhir yang dianggap "akhir semester" untuk pemeriksa penumpukan logbook (bawaan 2 = minggu 15–16).';

-- ---------------------------------------------------------------- konteks periode
create or replace function private.sa_konteks_periode(p_periode uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with p as (
    select x.*, coalesce(x.kuliah_mulai, (private.sa_masa_bawaan(x.nama)).mulai) m, coalesce(x.kuliah_selesai, (private.sa_masa_bawaan(x.nama)).selesai) s
    from sistemasisten.periode x where x.id = p_periode),
  g as (select g.target_pertemuan, g.minggu_uts, g.minggu_akhir from sistemasisten.pengaturan g where g.id),
  w as (select p.*, g.*, greatest(1, ceil((p.s - p.m + 1) / 7.0)::int) tot,
               case when private.sa_hari_ini() > p.s then greatest(1, ceil((p.s - p.m + 1) / 7.0)::int)
                    else least(greatest(1, ceil((p.s - p.m + 1) / 7.0)::int), greatest(0, (private.sa_hari_ini() - p.m) / 7)) end lewat
        from p cross join g)
  select jsonb_build_object('id', w.id, 'nama', w.nama, 'aktif', w.aktif, 'pendaftaran', w.pendaftaran,
    'kuliah_mulai', w.m, 'kuliah_selesai', w.s, 'hari_ini', private.sa_hari_ini(),
    'minggu_total', w.tot,
    'minggu_berjalan', case when private.sa_hari_ini() < w.m then 0 else least(w.tot, (least(private.sa_hari_ini(), w.s) - w.m) / 7 + 1) end,
    'minggu_lewat', w.lewat,
    'minggu_kuliah_lewat', (select count(*) from generate_series(1, w.lewat) i where i <> all (w.minggu_uts)),
    'minggu_uts', to_jsonb(w.minggu_uts), 'minggu_akhir', w.minggu_akhir,
    'akhir_mulai', w.m + 7 * greatest(0, w.tot - w.minggu_akhir),
    'selesai', private.sa_hari_ini() > w.s,
    'target', w.target_pertemuan,
    'harapan', case when private.sa_hari_ini() > w.s then w.target_pertemuan
                    else least(w.target_pertemuan, (select count(*) from generate_series(1, w.lewat) i where i <> all (w.minggu_uts))::int) end)
  from w
$$;

-- ---------------------------------------------------------------- analisis per log
-- terlambat = diisi > 3 hari setelah tanggal pertemuan; tumpukan = log susulan (terlambat, atau log ke-2 dst. yang diisi
-- pada hari yang sama untuk Praktikum / ke-3 dst. untuk Tutor); zona = 'akhir' bila diisi sejak awal jendela akhir semester.
create or replace function private.sa_log_analisis(p_pendaftaran uuid, p_mulai date, p_selesai date)
returns table (id uuid, tanggal date, isi date, tahu boolean, minggu int, terlambat boolean, tumpukan boolean, zona text,
               di_muka boolean, luar_jadwal boolean)
language sql stable security definer set search_path = '' as $$
  with k as (select kk.kebutuhan = 'Asisten Praktikum' prak, private.sa_hari_dow(kk.hari) dow
             from sistemasisten.pendaftaran d join sistemasisten.kelas kk on kk.id = d.kelas_id where d.id = p_pendaftaran),
  g as (select coalesce(gg.minggu_akhir, 2) akhir from sistemasisten.pengaturan gg where gg.id),
  l as (select x.id, x.tanggal, x.created_at, (x.created_at at time zone 'Asia/Jakarta')::date isi, private.sa_log_tahu(x) tahu
        from sistemasisten.logbook x where x.pendaftaran_id = p_pendaftaran),
  l2 as (select l.*, l.tahu and l.isi - l.tanggal > 3 telat from l),
  l3 as (select l2.*, case when l2.tahu and not l2.telat
                           then row_number() over (partition by l2.tahu and not l2.telat, l2.isi order by l2.tanggal, l2.created_at) end rn from l2)
  select l3.id, l3.tanggal, l3.isi, l3.tahu, floor((l3.tanggal - p_mulai) / 7.0)::int + 1, l3.telat,
         l3.tahu and (l3.telat or l3.rn > case when k.prak then 1 else 2 end),
         case when l3.tahu then case when l3.isi >= p_mulai + 7 * greatest(0, greatest(1, ceil((p_selesai - p_mulai + 1) / 7.0)::int) - g.akhir)
                                     then 'akhir' else 'tengah' end end,
         l3.tahu and l3.tanggal - l3.isi >= 2,
         coalesce(k.prak and k.dow is not null and extract(dow from l3.tanggal)::int <> k.dow, false)
  from l3 cross join k cross join g
$$;

-- ---------------------------------------------------------------- pemeriksa (signature sama dengan 20261127000100)
-- Temuan & bobot:
--   menumpuk_akhir   log susulan diisi di akhir semester: ≥3 → 3, 2 → 2, 1 → 0 (catatan).
--   diisi_di_muka    tanggal pertemuan ≥2 hari SETELAH diisi: ≥3 → 3, 2 → 2, 1 → 1.
--   isian_berulang   materi sama ≥2 kali lagi / satu tautan ≥3 log → 1.
--   catatan (bobot 0): menumpuk_tengah, jarak_rapat, luar_jadwal, jeda_panjang (≥3 minggu kuliah berturut-turut tanpa log).
-- Skor ≥3 mencurigakan · 1–2 perlu dicek · 0 wajar · tanpa log belum.
create or replace function private.sa_disiplin(p_pendaftaran uuid, p_mulai date, p_selesai date, p_hari_ini date, p_target int)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_prak boolean; v_uts smallint[]; v_akhir_mg int;
  v_tot int; v_lewat int; v_akhir_mulai date;
  v_n int := 0; v_hari int := 0; v_minggu int := 0; v_tahu int := 0;
  v_tumpuk_akhir int := 0; v_tumpuk_tengah int := 0; v_dimuka int := 0; v_luar int := 0;
  v_akhir_d1 date; v_akhir_d2 date;
  v_rapat int := 0; v_jeda int := 0; v_ganda int := 0; v_link int := 0;
  v_pertama date; v_terakhir date; v_diisi_terakhir date;
  v_kul int := 0; v_tertib int := 0; v_tertib_pct numeric; v_tertib_kat text;
  v_harapan int; v_lengkap text;
  v_temuan jsonb := '[]'; v_skor int := 0; v_status text; b int; v_l jsonb;
begin
  select k.kebutuhan = 'Asisten Praktikum' into v_prak
  from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where d.id = p_pendaftaran;
  select g.minggu_uts, g.minggu_akhir into v_uts, v_akhir_mg from sistemasisten.pengaturan g where g.id;
  v_uts := coalesce(v_uts, '{8,9}'); v_akhir_mg := coalesce(v_akhir_mg, 2);
  v_tot := greatest(1, ceil((p_selesai - p_mulai + 1) / 7.0)::int);
  v_lewat := case when p_hari_ini > p_selesai then v_tot else least(v_tot, greatest(0, (p_hari_ini - p_mulai) / 7)) end;
  v_akhir_mulai := p_mulai + 7 * greatest(0, v_tot - v_akhir_mg);

  select coalesce(jsonb_agg(to_jsonb(a)), '[]') into v_l from private.sa_log_analisis(p_pendaftaran, p_mulai, p_selesai) a;

  select count(*), count(distinct tanggal),
         count(distinct case when minggu between 1 and v_tot and minggu <> all (v_uts) then minggu end),
         count(*) filter (where tahu),
         count(*) filter (where tumpukan and zona = 'akhir'), count(*) filter (where tumpukan and zona = 'tengah'),
         count(*) filter (where di_muka), count(*) filter (where luar_jadwal),
         min(isi) filter (where tumpukan and zona = 'akhir'), max(isi) filter (where tumpukan and zona = 'akhir'),
         min(tanggal), max(tanggal), max(isi) filter (where tahu)
    into v_n, v_hari, v_minggu, v_tahu, v_tumpuk_akhir, v_tumpuk_tengah, v_dimuka, v_luar, v_akhir_d1, v_akhir_d2,
         v_pertama, v_terakhir, v_diisi_terakhir
  from jsonb_to_recordset(v_l) as t(tanggal date, isi date, tahu boolean, minggu int, tumpukan boolean, zona text, di_muka boolean, luar_jadwal boolean);

  select count(*) - count(distinct lower(regexp_replace(btrim(x.materi), '\s+', ' ', 'g'))) into v_ganda
  from sistemasisten.logbook x where x.pendaftaran_id = p_pendaftaran;
  select coalesce(max(c), 0) into v_link from (select count(*) c from sistemasisten.logbook x
    where x.pendaftaran_id = p_pendaftaran and x.link_dokumentasi is not null group by x.link_dokumentasi) z;
  with t as (select distinct tanggal from jsonb_to_recordset(v_l) as r(tanggal date)),
       gp as (select tanggal - lag(tanggal) over (order by tanggal) gap from t)
  select count(*) filter (where gap between 1 and 3) into v_rapat from gp;

  -- tertib tiap pekan: minggu kuliah (tanpa UTS) yang sudah lewat & punya log yang diisi DI pekan itu (paling lambat 2 hari sesudahnya; diisi di muka tidak dihitung)
  select count(*), count(*) filter (where exists (select 1 from jsonb_to_recordset(v_l) l(minggu int, tahu boolean, isi date) where l.minggu = i
                                                   and (not l.tahu or l.isi between p_mulai + 7 * (i - 1) and p_mulai + 7 * i - 1 + 2)))
    into v_kul, v_tertib
  from generate_series(1, v_lewat) i where i <> all (v_uts);
  -- jeda: minggu kuliah berturut-turut (sudah lewat, tanpa UTS) tanpa log
  select coalesce(max(len), 0) into v_jeda from (
    select count(*) len from (
      select i, kosong, sum(case when kosong then 0 else 1 end) over (order by i) grp
      from (select i, not exists (select 1 from jsonb_to_recordset(v_l) l(minggu int, tahu boolean, isi date) where l.minggu = i) kosong
            from generate_series(1, v_lewat) i where i <> all (v_uts)) a) b
    where kosong group by grp) c;

  v_tertib_pct := case when v_kul > 0 then round(100.0 * v_tertib / v_kul, 1) end;
  v_tertib_kat := case when v_kul = 0 then 'belum_waktunya' when v_n = 0 then 'belum'
                       when v_tertib * 10 >= v_kul * 8 then 'tertib' when v_tertib * 2 >= v_kul then 'cukup' else 'kurang' end;
  v_harapan := case when p_hari_ini > p_selesai then p_target else least(p_target, v_kul) end;
  v_lengkap := case when v_harapan = 0 then 'belum_waktunya' when v_n >= v_harapan then 'sesuai'
                    when v_n * 2 >= v_harapan then 'kurang' else 'sangat_kurang' end;

  -- temuan
  if v_tumpuk_akhir >= 1 then
    b := case when v_tumpuk_akhir >= 3 then 3 when v_tumpuk_akhir = 2 then 2 else 0 end;
    v_temuan := v_temuan || jsonb_build_object('kode', 'menumpuk_akhir', 'bobot', b, 'label', 'Menumpuk di akhir semester',
      'detail', format('%s log susulan diisi %s (akhir semester mulai %s)', v_tumpuk_akhir,
                       case when v_akhir_d1 = v_akhir_d2 then 'pada ' || to_char(v_akhir_d1, 'DD-MM-YYYY')
                            else to_char(v_akhir_d1, 'DD-MM') || ' s.d. ' || to_char(v_akhir_d2, 'DD-MM-YYYY') end,
                       to_char(v_akhir_mulai, 'DD-MM-YYYY')));
    v_skor := v_skor + b;
  end if;
  if v_dimuka >= 1 then
    b := least(3, v_dimuka);
    v_temuan := v_temuan || jsonb_build_object('kode', 'diisi_di_muka', 'bobot', b, 'label', 'Diisi sebelum pertemuan terjadi',
      'detail', format('%s log bertanggal ≥ 2 hari setelah waktu pengisian', v_dimuka));
    v_skor := v_skor + b;
  end if;
  if v_ganda >= 2 or v_link >= 3 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'isian_berulang', 'bobot', 1, 'label', 'Isian berulang',
      'detail', concat_ws('; ', case when v_ganda >= 2 then format('%s log memakai materi yang sama', v_ganda) end,
                               case when v_link >= 3 then format('satu tautan dokumentasi dipakai %s log', v_link) end));
    v_skor := v_skor + 1;
  end if;
  if v_tumpuk_tengah >= 1 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'menumpuk_tengah', 'bobot', 0, 'label', 'Menumpuk di tengah semester (diperbolehkan)',
      'detail', format('%s log susulan diisi sebelum akhir semester', v_tumpuk_tengah));
  end if;
  if v_prak and v_rapat >= 2 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'jarak_rapat', 'bobot', 0, 'label', 'Jarak antar-praktikum rapat',
      'detail', format('%s pasang pertemuan berjarak 1–3 hari', v_rapat));
  end if;
  if v_prak and v_n >= 3 and v_luar * 2 >= v_n then
    v_temuan := v_temuan || jsonb_build_object('kode', 'luar_jadwal', 'bobot', 0, 'label', 'Tidak sesuai hari jadwal',
      'detail', format('%s dari %s log bukan pada hari jadwal kelas', v_luar, v_n));
  end if;
  if v_n > 0 and v_jeda >= 3 then
    v_temuan := v_temuan || jsonb_build_object('kode', 'jeda_panjang', 'bobot', 0, 'label', 'Jeda panjang tanpa log',
      'detail', format('%s minggu kuliah berturut-turut tanpa log (minggu UTS tidak dihitung)', v_jeda));
  end if;
  v_status := case when v_n = 0 then 'belum' when v_skor >= 3 then 'mencurigakan' when v_skor >= 1 then 'perlu_dicek' else 'wajar' end;

  return jsonb_build_object(
    'jumlah_log', v_n, 'hari_berbeda', v_hari, 'minggu_tercakup', v_minggu, 'waktu_isi_diketahui', v_tahu,
    'tumpuk_akhir', v_tumpuk_akhir, 'tumpuk_tengah', v_tumpuk_tengah, 'di_muka', v_dimuka, 'jarak_rapat', v_rapat,
    'luar_jadwal', v_luar, 'jeda_minggu', v_jeda, 'log_pertama', v_pertama, 'log_terakhir', v_terakhir, 'diisi_terakhir', v_diisi_terakhir,
    'minggu_kuliah_lewat', v_kul, 'minggu_tertib', v_tertib, 'tertib_pct', v_tertib_pct, 'ketertiban', v_tertib_kat,
    'harapan', v_harapan, 'kelengkapan', v_lengkap, 'temuan', v_temuan, 'skor', v_skor, 'status', v_status);
end $$;

-- ---------------------------------------------------------------- rincian logbook (tanda per log mengikuti aturan baru)
create or replace function sistemasisten.eks_logbook(p_pendaftaran uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d sistemasisten.pendaftaran; v_ctx jsonb; v_m date; v_s date;
begin
  perform private.sa_cek_eksekutif();
  select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  if not found then raise exception 'Data asisten tidak ditemukan.'; end if;
  v_ctx := private.sa_konteks_periode((select k.periode_id from sistemasisten.kelas k where k.id = d.kelas_id));
  v_m := (v_ctx ->> 'kuliah_mulai')::date; v_s := (v_ctx ->> 'kuliah_selesai')::date;
  return jsonb_build_object(
    'asisten', (select jsonb_build_object('nama', o.nama, 'nim', m.nim, 'email', o.email) from core.orang o
                left join core.mahasiswa m on m.orang_id = o.id where o.id = d.orang_id),
    'kelas', (select jsonb_build_object('kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'hari', k.hari,
                                        'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
                                        'dosen', (select string_agg(coalesce(dd.kode_dosen, o.nama), ', ' order by kd.urutan) from sistemasisten.kelas_dosen kd
                                                  join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id where kd.kelas_id = k.id))
              from sistemasisten.kelas k where k.id = d.kelas_id),
    'periode', v_ctx,
    'hasil', private.sa_disiplin(d.id, v_m, v_s, private.sa_hari_ini(), (v_ctx ->> 'target')::int),
    'catatan', (select jsonb_build_object('status', c.status, 'catatan', c.catatan, 'updated_at', c.updated_at,
                                          'oleh', (select z.nama from core.orang z where z.id = c.dibuat_oleh))
                from sistemasisten.catatan_disiplin c where c.pendaftaran_id = d.id),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'tanggal', x.tanggal, 'minggu_ke', x.minggu_ke, 'jam_mulai', to_char(x.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(x.jam_selesai, 'HH24:MI'),
        'materi', x.materi, 'jenis', x.jenis, 'jumlah_hadir', x.jumlah_hadir, 'link_dokumentasi', x.link_dokumentasi,
        'catatan_dosen', x.catatan_dosen, 'sumber', x.sumber,
        'diisi', case when a.tahu then x.created_at end, 'minggu_kuliah', a.minggu,
        'tanda', array_remove(array[
          case when a.tumpukan and a.zona = 'akhir' then 'menumpuk_akhir' end,
          case when a.tumpukan and a.zona = 'tengah' then 'menumpuk_tengah' end,
          case when a.di_muka then 'diisi_di_muka' end,
          case when a.luar_jadwal then 'luar_jadwal' end], null))
        order by x.tanggal, x.jam_mulai, x.created_at)
      from sistemasisten.logbook x join private.sa_log_analisis(d.id, v_m, v_s) a on a.id = x.id), '[]'));
end $$;

-- ---------------------------------------------------------------- referensi & pengaturan (+ minggu UTS, jendela akhir)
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
                                     'target_media_tahun', g.target_media_tahun, 'target_pertemuan', g.target_pertemuan,
                                     'minggu_uts', array_to_string(g.minggu_uts, ', '), 'minggu_akhir', g.minggu_akhir, 'updated_at', g.updated_at));
end $$;

create or replace function sistemasisten.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v sistemasisten.pengaturan; v_me uuid := private.sa_cek_admin('mengubah pengaturan'); v_uts smallint[];
begin
  if p ? 'minggu_uts' then
    begin
      select coalesce(array_agg(distinct x::smallint order by x::smallint), '{}') into v_uts
      from regexp_split_to_table(coalesce(p ->> 'minggu_uts', ''), '[^0-9]+') x where x <> '';
    exception when others then raise exception 'Minggu UTS tidak valid (contoh: 8, 9).';
    end;
  end if;
  begin
    update sistemasisten.pengaturan set
      maks_mk = coalesce(nullif(p ->> 'maks_mk', '')::smallint, maks_mk),
      grup_wa_url = case when p ? 'grup_wa_url' then private.sa_url(p ->> 'grup_wa_url', 'Tautan grup WhatsApp') else grup_wa_url end,
      ketentuan_url = case when p ? 'ketentuan_url' then private.sa_url(p ->> 'ketentuan_url', 'Tautan ketentuan asisten') else ketentuan_url end,
      target_media_bulan = coalesce(nullif(p ->> 'target_media_bulan', '')::smallint, target_media_bulan),
      target_media_tahun = coalesce(nullif(p ->> 'target_media_tahun', '')::smallint, target_media_tahun),
      target_pertemuan = coalesce(nullif(p ->> 'target_pertemuan', '')::smallint, target_pertemuan),
      minggu_uts = coalesce(v_uts, minggu_uts),
      minggu_akhir = coalesce(nullif(p ->> 'minggu_akhir', '')::smallint, minggu_akhir),
      diubah_oleh = v_me, updated_at = now()
    where id returning * into v;
  exception when check_violation then
    raise exception 'Pengaturan tidak valid (maks. MK 1–5, target pertemuan 1–30, minggu UTS 1–30 maks. 4 minggu, akhir semester 1–6 minggu, tautan https://).';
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
revoke all on function sistemasisten.eks_logbook(uuid), sistemasisten.referensi(), sistemasisten.simpan_pengaturan(jsonb) from public, anon;
grant execute on function sistemasisten.eks_logbook(uuid), sistemasisten.referensi(), sistemasisten.simpan_pengaturan(jsonb) to authenticated;
grant execute on all functions in schema sistemasisten to service_role;
notify pgrst, 'reload schema';

select g.target_pertemuan, g.minggu_uts, g.minggu_akhir from sistemasisten.pengaturan g;
