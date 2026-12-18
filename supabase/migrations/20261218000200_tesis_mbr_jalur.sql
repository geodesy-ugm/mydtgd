-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Tesis - Jalur publikasi Magister by Research (18 Des 2026, revisi)
--
-- Koreksi atas 20261218000100_tesis_mbr.sql: mahasiswa MBR TIDAK selalu dua publikasi. Sesuai peraturan:
--   MBR: tesis + paling sedikit 1 publikasi di jurnal internasional bereputasi ATAU
--        2 publikasi di prosiding seminar/konferensi internasional bereputasi.
--   -> tugas_akhir.jumlah_naskah (1 | 2; 2 hanya untuk MBR). NA tesis memakai rata-rata naskah 1 & 2
--      bila jumlah_naskah = 2, selain itu naskah 1 saja (sama dengan Reguler).
-- Isi:
--  1. kolom jumlah_naskah (+ isian awal: tesis MBR yang sudah ada -> 2, agar perilaku 000100 tetap)
--  2. private.tesis_dua_naskah(); private.tesis_mbr() kini = punya dua naskah (dipakai trigger & simpan_publikasi)
--  3. trigger ganti program/jumlah naskah: membuat / menghapus ujian Naskah Publikasi 2
--  4. v_rekap, v_ta, v_kartu_ujian (+ jumlah_naskah), previu_nilai, ringkasan_nilai
--  5. pendaftaran Google Form (kolom L-S): jalur mahasiswa, jalur/status/nama jurnal-konferensi publikasi 1 & 2,
--     judul artikel naskah 2 -> program, jumlah naskah, data publikasi saat diproses (+ peringatan bila tidak
--     sesuai syarat MBR; tidak menolak).
-- Jalankan SETELAH 20261218000100_tesis_mbr.sql. Aman dijalankan ulang.
-- =====================================================================

-- 1. jumlah naskah publikasi
do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'sipintas' and table_name = 'tugas_akhir' and column_name = 'jumlah_naskah') then
    alter table sipintas.tugas_akhir add column jumlah_naskah smallint not null default 1;
    -- 000100: semua MBR dua naskah -> pertahankan; admin dapat mengubah ke jalur jurnal (1 naskah)
    update sipintas.tugas_akhir set jumlah_naskah = 2 where jenis = 'tesis' and program = 'mbr';
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tugas_akhir_jumlah_naskah_check') then
    alter table sipintas.tugas_akhir add constraint tugas_akhir_jumlah_naskah_check
      check (jumlah_naskah in (1, 2) and (jumlah_naskah = 1 or (jenis = 'tesis' and program = 'mbr')));
  end if;
end $$;
comment on column sipintas.tugas_akhir.jumlah_naskah is
  'Tesis: jumlah naskah publikasi yang dinilai. 1 = Reguler, atau MBR jalur jurnal internasional bereputasi; 2 = MBR jalur 2 prosiding konferensi internasional bereputasi (NA memakai rata-rata naskah 1 & 2).';
comment on column sipintas.tugas_akhir.program is
  'Tesis: reguler atau mbr (Magister by Research). Jumlah naskah publikasi: kolom jumlah_naskah.';

-- program Reguler selalu satu naskah (admin cukup mengganti program)
create or replace function private.tesis_program_naskah()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.program is distinct from 'mbr' then new.jumlah_naskah := 1; end if;
  return new;
end $$;
drop trigger if exists trg_program_naskah on sipintas.tugas_akhir;
create trigger trg_program_naskah before insert or update of program, jumlah_naskah on sipintas.tugas_akhir
  for each row execute function private.tesis_program_naskah();

-- 2. dua naskah?
create or replace function private.tesis_dua_naskah(p_ta uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select t.jenis = 'tesis' and t.program = 'mbr' and t.jumlah_naskah = 2
                   from sipintas.tugas_akhir t where t.id = p_ta), false)
$$;
-- nama lama (dipakai tesis_buat_publikasi & simpan_publikasi dari 000100): kini berarti "punya dua naskah"
create or replace function private.tesis_mbr(p_ta uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.tesis_dua_naskah(p_ta)
$$;
revoke execute on function private.tesis_dua_naskah(uuid), private.tesis_mbr(uuid) from public, anon;
grant execute on function private.tesis_dua_naskah(uuid), private.tesis_mbr(uuid) to authenticated;

-- 3. ganti program / jumlah naskah: satu -> dua naskah membuat Naskah Publikasi 2 (bila seminar tesis sudah ada);
--    dua -> satu menghapus Naskah Publikasi 2 yang belum dinilai (ditolak bila sudah ada nilai).
create or replace function private.tesis_ganti_program()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_ak sipintas.ujian%rowtype;
  v_lama boolean := old.jenis = 'tesis' and old.program = 'mbr' and old.jumlah_naskah = 2;
  v_baru boolean := new.jenis = 'tesis' and new.program = 'mbr' and new.jumlah_naskah = 2;
begin
  if v_lama = v_baru then return null; end if;
  if v_baru then
    select u.* into v_ak from sipintas.ujian u
     where u.tugas_akhir_id = new.id and u.tahap = 'akhir' and u.status <> 'dibatalkan' order by u.percobaan desc limit 1;
    if v_ak.id is not null and not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = new.id
                                           and u.tahap = 'publikasi' and u.ke = 2 and u.status <> 'dibatalkan') then
      insert into sipintas.ujian (tugas_akhir_id, tahap, ke, percobaan, tanggal, jam_mulai, jam_selesai, ruang)
      select new.id, 'publikasi', 2, coalesce(max(u.percobaan), 0) + 1, v_ak.tanggal, v_ak.jam_mulai, v_ak.jam_selesai, v_ak.ruang
      from sipintas.ujian u where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2;
    end if;
  else
    if exists (select 1 from sipintas.penilaian p join sipintas.ujian u on u.id = p.ujian_id
               where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2) then
      raise exception 'Naskah Publikasi 2 sudah dinilai; tesis tidak dapat diubah menjadi satu naskah publikasi.' using errcode = '23514';
    end if;
    delete from sipintas.ujian u where u.tugas_akhir_id = new.id and u.tahap = 'publikasi' and u.ke = 2;
  end if;
  return null;
end $$;
drop trigger if exists trg_ganti_program on sipintas.tugas_akhir;
create trigger trg_ganti_program after update of program, jumlah_naskah on sipintas.tugas_akhir
  for each row execute function private.tesis_ganti_program();

-- 4. view & RPC nilai: dua naskah = jumlah_naskah 2 (bukan lagi semua MBR)
-- 5.6 rekap: nilai per naskah (percobaan terbaru per ke); tesis MBR memakai rata-rata naskah 1 & 2
create or replace view sipintas.v_rekap with (security_invoker = true) as
 WITH per_ke AS (
         SELECT DISTINCT ON (v.tugas_akhir_id, v.tahap, v.ke) v.tugas_akhir_id, v.tahap, v.ke, v.nilai_ujian
           FROM sipintas.v_nilai_ujian v
          ORDER BY v.tugas_akhir_id, v.tahap, v.ke, v.percobaan DESC
        ), pub AS (
         SELECT k.tugas_akhir_id,
            max(k.nilai_ujian) FILTER (WHERE k.ke = 1) AS n1,
            max(k.nilai_ujian) FILTER (WHERE k.ke = 2) AS n2
           FROM per_ke k
          WHERE k.tahap = 'publikasi'::text
          GROUP BY k.tugas_akhir_id
        ), tahap_ta AS (
         SELECT t_1.id, bt.tahap, bt.bobot,
                CASE
                    WHEN bt.tahap = 'publikasi'::text AND t_1.jumlah_naskah = 2 THEN
                    CASE WHEN p.n1 IS NOT NULL AND p.n2 IS NOT NULL THEN (p.n1 + p.n2) / 2::numeric ELSE NULL::numeric END
                    WHEN bt.tahap = 'publikasi'::text THEN p.n1
                    ELSE k.nilai_ujian
                END AS nilai
           FROM sipintas.tugas_akhir t_1
             JOIN sipintas.bobot_tahap bt ON bt.jenis = t_1.jenis
             LEFT JOIN per_ke k ON k.tugas_akhir_id = t_1.id AND k.tahap = bt.tahap AND k.ke = 1
             LEFT JOIN pub p ON p.tugas_akhir_id = t_1.id
        ), na AS (
         SELECT x.id,
                CASE
                    WHEN count(*) FILTER (WHERE x.nilai IS NULL) = 0 THEN round(sum(x.bobot * x.nilai) / sum(x.bobot), 2)
                    ELSE NULL::numeric
                END AS nilai_ta
           FROM tahap_ta x
          GROUP BY x.id
        )
 SELECT t.id AS tugas_akhir_id,
    t.jenis,
    t.status,
    t.mahasiswa_id,
    m.nim,
    o.nama,
    t.judul_proposal,
    t.judul_akhir,
    pr.nilai_ujian AS nilai_proposal,
    ak.nilai_ujian AS nilai_akhir,
    na.nilai_ta,
    sipintas.huruf(na.nilai_ta, t.jenis) AS huruf,
        CASE
            WHEN t.jumlah_naskah = 2 THEN
            CASE WHEN pub.n1 IS NOT NULL AND pub.n2 IS NOT NULL THEN (pub.n1 + pub.n2) / 2::numeric ELSE NULL::numeric END
            ELSE pub.n1
        END AS nilai_publikasi,
    t.program,
    pub.n1 AS nilai_publikasi1,
    pub.n2 AS nilai_publikasi2,
    t.jumlah_naskah
   FROM sipintas.tugas_akhir t
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN na ON na.id = t.id
     LEFT JOIN per_ke pr ON pr.tugas_akhir_id = t.id AND pr.tahap = 'proposal'::text AND pr.ke = 1
     LEFT JOIN per_ke ak ON ak.tugas_akhir_id = t.id AND ak.tahap = 'akhir'::text AND ak.ke = 1
     LEFT JOIN pub ON pub.tugas_akhir_id = t.id;
grant select on sipintas.v_rekap to authenticated;

-- 5.7 v_ta: + program, ujian naskah publikasi ke-2
create or replace view sipintas.v_ta with (security_invoker = true) as
SELECT t.id,
    t.jenis,
    t.status,
    t.judul_proposal,
    t.judul_akhir,
    t.link_proposal,
    t.link_naskah,
    t.catatan_admin,
    t.sumber,
    t.created_at,
    t.updated_at,
    t.mahasiswa_id,
    m.nim,
    o.nama,
    o.email,
    m.angkatan,
    pb.orang_id AS pembimbing_id,
    COALESCE(pd.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama) AS pembimbing,
    pd.kode_dosen AS pembimbing_kode,
    pr.id AS proposal_id,
    pr.tanggal AS proposal_tanggal,
    pr.status AS proposal_status,
    pr.dikunci AS proposal_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pr.id AND x.dikunci) AS proposal_final,
    ak.id AS akhir_id,
    ak.tanggal AS akhir_tanggal,
    ak.status AS akhir_status,
    ak.dikunci AS akhir_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = ak.id AND x.dikunci) AS akhir_final,
    pu.id AS publikasi_id,
    pu.status AS publikasi_status,
    pu.dikunci AS publikasi_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pu.id AND x.dikunci) AS publikasi_final,
    pub.jenis_publikasi,
    pub.status_publikasi,
    pub.nama_venue,
    pub.link_naskah AS link_publikasi,
    pb2.orang_id AS pembimbing2_id,
    COALESCE(pd2.nama_gelar, private.gelar_tamu(pb2.orang_id), po2.nama) AS pembimbing2,
    pb3.orang_id AS pembimbing3_id,
    COALESCE(pd3.nama_gelar, private.gelar_tamu(pb3.orang_id), po3.nama) AS pembimbing3,
    m.jenjang,
    t.tanggal_mulai,
    t.tanggal_selesai,
    t.program,
    pu2.id AS publikasi2_id,
    pu2.status AS publikasi2_status,
    pu2.dikunci AS publikasi2_dikunci,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian x
          WHERE x.ujian_id = pu2.id AND x.dikunci) AS publikasi2_final,
    t.jumlah_naskah
   FROM sipintas.tugas_akhir t
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN sipintas.pembimbing pb ON pb.tugas_akhir_id = t.id AND pb.urutan = 1
     LEFT JOIN core.orang po ON po.id = pb.orang_id
     LEFT JOIN core.dosen pd ON pd.orang_id = pb.orang_id
     LEFT JOIN sipintas.pembimbing pb2 ON pb2.tugas_akhir_id = t.id AND pb2.urutan = 2
     LEFT JOIN core.orang po2 ON po2.id = pb2.orang_id
     LEFT JOIN core.dosen pd2 ON pd2.orang_id = pb2.orang_id
     LEFT JOIN sipintas.pembimbing pb3 ON pb3.tugas_akhir_id = t.id AND pb3.urutan = 3
     LEFT JOIN core.orang po3 ON po3.id = pb3.orang_id
     LEFT JOIN core.dosen pd3 ON pd3.orang_id = pb3.orang_id
     LEFT JOIN sipintas.publikasi pub ON pub.tugas_akhir_id = t.id AND pub.ke = 1
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'proposal'::text AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pr ON true
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'akhir'::text AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) ak ON true
     LEFT JOIN LATERAL ( SELECT u.id,
            u.tugas_akhir_id,
            u.tahap,
            u.percobaan,
            u.tanggal,
            u.jam_mulai,
            u.jam_selesai,
            u.ruang,
            u.hasil,
            u.status,
            u.dikunci,
            u.created_at,
            u.updated_at,
            u.ke,
            u.hasil_teks,
            u.catatan_ba
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'publikasi'::text AND u.ke = 1 AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pu ON true
     LEFT JOIN LATERAL ( SELECT u.id, u.status, u.dikunci
           FROM sipintas.ujian u
          WHERE u.tugas_akhir_id = t.id AND u.tahap = 'publikasi'::text AND u.ke = 2 AND u.status <> 'dibatalkan'::text
          ORDER BY u.percobaan DESC
         LIMIT 1) pu2 ON true;

-- 5.8 v_kartu_ujian: + program (label "Naskah Publikasi 1/2")
create or replace view sipintas.v_kartu_ujian with (security_invoker = true) as
SELECT u.id AS ujian_id,
    u.tahap,
    u.percobaan,
    u.tanggal,
    u.jam_mulai,
    u.ruang,
    u.status AS status_ujian,
    u.dikunci,
    t.id AS tugas_akhir_id,
    t.jenis,
    t.status AS status_ta,
    o.nama,
    m.nim,
        CASE
            WHEN u.tahap = 'publikasi'::text AND t.jenis = 'disertasi'::text THEN COALESCE(( SELECT p.judul
               FROM sipintas.publikasi p
              WHERE p.tugas_akhir_id = t.id AND p.ke = u.ke), COALESCE(t.judul_akhir, t.judul_proposal))
            WHEN u.tahap = ANY (ARRAY['proposal'::text, 'komprehensif'::text]) THEN t.judul_proposal
            ELSE COALESCE(t.judul_akhir, t.judul_proposal)
        END AS judul,
        CASE
            WHEN u.tahap = ANY (ARRAY['proposal'::text, 'komprehensif'::text]) THEN t.link_proposal
            WHEN u.tahap = 'publikasi'::text THEN ( SELECT p.link_naskah
               FROM sipintas.publikasi p
              WHERE p.tugas_akhir_id = t.id AND p.ke = u.ke)
            ELSE t.link_naskah
        END AS link_naskah,
    ( SELECT string_agg(COALESCE(d.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama), '; '::text ORDER BY pb.urutan) AS string_agg
           FROM sipintas.pembimbing pb
             JOIN core.orang po ON po.id = pb.orang_id
             LEFT JOIN core.dosen d ON d.orang_id = pb.orang_id
          WHERE pb.tugas_akhir_id = t.id) AS pembimbing,
    private.peran_saya_di_ujian(u.id) AS peran_saya,
    ( SELECT p.dikunci
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.peran = private.peran_saya_di_ujian(u.id)) AS penilaian_saya_final,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.dikunci) AS jumlah_final,
    u.ke,
    tj.label AS label_tahap,
    tj.urutan AS urutan_tahap,
    ( SELECT pt.label
           FROM sipintas.peran_tahap pt
          WHERE pt.jenis = t.jenis AND pt.tahap = u.tahap AND pt.peran = private.peran_saya_di_ujian(u.id)) AS label_peran_saya,
    private.penulis_ba_saya(u.id) AS penulis_ba_saya,
    ( SELECT count(*) AS count
           FROM sipintas.penguji g
          WHERE g.ujian_id = u.id) AS jumlah_penguji,
    ( SELECT private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at) AS penilaian_terkirim
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND p.peran = private.peran_saya_di_ujian(u.id)) AS penilaian_saya_terkirim,
    ( SELECT count(*) AS count
           FROM sipintas.penilaian p
          WHERE p.ujian_id = u.id AND private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at)) AS jumlah_terkirim,
    ( SELECT mn.disepakati_at
           FROM sipintas.musyawarah_nilai mn
          WHERE mn.ujian_id = u.id) AS disepakati_at,
    t.program,
    t.jumlah_naskah
   FROM sipintas.ujian u
     JOIN sipintas.tugas_akhir t ON t.id = u.tugas_akhir_id
     JOIN core.mahasiswa m ON m.orang_id = t.mahasiswa_id
     JOIN core.orang o ON o.id = t.mahasiswa_id
     LEFT JOIN sipintas.tahap_jenis tj ON tj.jenis = t.jenis AND tj.tahap = u.tahap;

-- 5.9 previu_nilai: per tahap DAN per naskah (ke) + program
CREATE OR REPLACE FUNCTION sipintas.previu_nilai(p_ujian_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saya uuid := private.orang_saya();
  v_ta uuid; v_jenis text;
begin
  select u.tugas_akhir_id, t.jenis into v_ta, v_jenis
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian_id;
  if v_ta is null then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if v_saya is null or not (private.pantau_sipintas(v_jenis)
       or exists (select 1 from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = v_saya)) then
    raise exception 'Previu nilai hanya untuk penguji ujian ini, admin, atau pemantau.' using errcode = '42501';
  end if;
  return (
    with akhir as (
      select distinct on (u.tahap, u.ke) u.id, u.tahap, u.ke, u.percobaan, u.status, u.dikunci, u.tanggal
      from sipintas.ujian u where u.tugas_akhir_id = v_ta and u.status <> 'dibatalkan'
      order by u.tahap, u.ke, u.percobaan desc)
    select jsonb_build_object('jenis', v_jenis, 'program', (select t.program from sipintas.tugas_akhir t where t.id = v_ta),
      'jumlah_naskah', (select t.jumlah_naskah from sipintas.tugas_akhir t where t.id = v_ta),
      'ujian', coalesce(jsonb_agg(jsonb_build_object(
      'ujian_id', a.id, 'tahap', a.tahap, 'ke', a.ke, 'percobaan', a.percobaan, 'status', a.status, 'dikunci', a.dikunci, 'tanggal', a.tanggal,
      'perlu_musyawarah', private.perlu_musyawarah(a.id),
      'musyawarah', (select jsonb_build_object('disepakati_at', mn.disepakati_at, 'cara', mn.cara)
                     from sipintas.musyawarah_nilai mn where mn.ujian_id = a.id),
      'nilai', (select coalesce(jsonb_agg(jsonb_build_object('peran', g.peran, 'nilai', p.nilai, 'dikunci', coalesce(p.dikunci, false),
                                                             'ada', p.id is not null, 'saya', g.orang_id = v_saya,
                                                             'terkirim', coalesce(private.penilaian_terkirim(p.dikunci, p.nilai, p.dikirim_at, p.updated_at), false),
                                                             'dikirim_at', p.dikirim_at)), '[]'::jsonb)
                from sipintas.penguji g left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran
                where g.ujian_id = a.id))), '[]'::jsonb))
    from akhir a);
end $function$;

-- 5.10 ringkasan_nilai: + program, nilai publikasi 1 & 2
CREATE OR REPLACE FUNCTION sipintas.ringkasan_nilai(p_tugas_akhir_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saya uuid := private.orang_saya();
  r      record;
begin
  if v_saya is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;
  if not (
       private.pantau_sipintas(private.jenis_ta(p_tugas_akhir_id))
    or exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_tugas_akhir_id and p.orang_id = v_saya)
    or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
               where u.tugas_akhir_id = p_tugas_akhir_id and g.orang_id = v_saya)
  ) then
    raise exception 'Hanya pembimbing, penguji, admin, atau pemantau yang dapat melihat ringkasan nilai.' using errcode = '42501';
  end if;

  if private.jenis_ta(p_tugas_akhir_id) = 'disertasi' then
    select * into r from sipintas.v_rekap_disertasi v where v.tugas_akhir_id = p_tugas_akhir_id;
    return jsonb_build_object(
      'nilai_komprehensif', r.nilai_komprehensif, 'huruf_komprehensif', r.huruf_komprehensif,
      'nilai_seminar1',     r.nilai_seminar1,     'huruf_seminar1',     r.huruf_seminar1,
      'nilai_seminar2',     r.nilai_seminar2,     'huruf_seminar2',     r.huruf_seminar2,
      'nilai_kelayakan',    r.nilai_kelayakan,    'huruf_kelayakan',    r.huruf_kelayakan,
      'nilai_publikasi',    r.nilai_publikasi,    'huruf_publikasi',    r.huruf_publikasi,
      'nilai_tertutup',     r.nilai_tertutup,     'huruf_tertutup',     r.huruf_tertutup,
      'nilai_naskah_akhir', r.nilai_naskah_akhir, 'huruf_naskah_akhir', r.huruf_naskah_akhir,
      'nilai_kinerja',      r.nilai_kinerja,      'huruf_kinerja',      r.huruf_kinerja,
      'jumlah_publikasi',   r.jumlah_publikasi);
  end if;

  select v.nilai_proposal, v.nilai_akhir, v.nilai_publikasi, v.nilai_ta, v.huruf,
         v.program, v.nilai_publikasi1, v.nilai_publikasi2, v.jumlah_naskah into r
  from sipintas.v_rekap v where v.tugas_akhir_id = p_tugas_akhir_id;
  return jsonb_build_object(
    'nilai_proposal',  round(r.nilai_proposal, 2),
    'nilai_akhir',     round(r.nilai_akhir, 2),
    'nilai_publikasi', round(r.nilai_publikasi, 2),
    'nilai_ta',        r.nilai_ta,
    'huruf',           r.huruf,
    'program',         r.program,
    'nilai_publikasi1', round(r.nilai_publikasi1, 2),
    'nilai_publikasi2', round(r.nilai_publikasi2, 2),
    'jumlah_naskah',   r.jumlah_naskah);
end $function$;


-- 5. pendaftaran Google Form tesis: kolom L-S (18 Des)
create or replace function private.ta_teks(p text, n int)
returns text language sql immutable set search_path = '' as $$
  select nullif(left(btrim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')), n), '')
$$;

-- "Reguler" / "MBR" / "Magister by Research"
create or replace function private.tesis_program_form(p text)
returns text language sql immutable set search_path = '' as $$
  select case when lower(coalesce(p, '')) ~ 'mbr|research' then 'mbr'
              when lower(coalesce(p, '')) ~ 'reguler|regular' then 'reguler' end
$$;

-- pilihan form -> sipintas.jenis_publikasi.kode:
--   Jurnal Internasional -> jurnal_internasional; Jurnal Nasional (Sinta 1 - Sinta 2) -> jurnal_sinta_1_2;
--   Jurnal Nasional (Sinta 3 - Sinta 6) -> jurnal_sinta_3_4; Konferensi Internasional/Nasional -> konferensi_*
create or replace function private.tesis_jenis_publikasi_form(p text)
returns text language sql stable set search_path = '' as $$
  select case
    when x = '' then null
    when exists (select 1 from sipintas.jenis_publikasi j where j.kode = x) then x
    when x ~ 'konferensi|seminar|prosiding|conference|proceeding' then
      case when x ~ 'internasional|international' then 'konferensi_internasional' else 'konferensi_nasional' end
    when x ~ 'jurnal|journal' then
      case when x ~ 'internasional|international' then 'jurnal_internasional'
           when x ~ 'sinta\s*[12]\M' then 'jurnal_sinta_1_2'
           when x ~ 'sinta\s*[3-6]' then 'jurnal_sinta_3_4'
           else 'jurnal_nasional' end
  end
  from (select lower(btrim(coalesce(p, ''))) as x) s
$$;

create or replace function private.tesis_status_publikasi_form(p text)
returns text language sql immutable set search_path = '' as $$
  select case when x ~ 'accept|diterima' then 'diterima'
              when x ~ 'publish|terbit|dipublikasikan' then 'dipublikasikan'
              when x ~ 'present' then 'dipresentasikan'
              when x ~ 'submit' then 'submitted' end
  from (select lower(coalesce(p, '')) as x) s
$$;

alter table sipintas.pendaftaran add column if not exists jalur_mahasiswa text check (length(jalur_mahasiswa) <= 100);
alter table sipintas.pendaftaran add column if not exists publikasi_form jsonb;
comment on column sipintas.pendaftaran.jalur_mahasiswa is 'Tesis: "Jalur Mahasiswa" dari form (Reguler / MBR) -> tugas_akhir.program saat diproses.';
comment on column sipintas.pendaftaran.publikasi_form is
  'Tesis: {"1": {jalur, status, nama}, "2": {jalur, status, nama, judul}} teks pilihan form -> sipintas.publikasi saat diproses.';

create or replace function private.ta_simpan_pendaftaran(p_jenis text, p_tahap text, x jsonb, p_sumber text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_waktu timestamptz; v_nim text; v_id uuid; v_link text; v_link2 text;
  v_pb text := nullif(left(btrim(coalesce(x ->> 'pembimbing', '')), 300), '');
  v_pb2 text := nullif(left(btrim(coalesce(x ->> 'pembimbing2', '')), 300), '');
  -- tesis (form 18 Des): jalur mahasiswa + data publikasi 1 & 2 (teks pilihan form, dipetakan saat diproses)
  v_pub jsonb := jsonb_strip_nulls(jsonb_build_object(
    '1', nullif(jsonb_strip_nulls(jsonb_build_object(
           'jalur', private.ta_teks(x ->> 'jalur_publikasi1', 200), 'status', private.ta_teks(x ->> 'status_publikasi1', 100),
           'nama', private.ta_teks(x ->> 'nama_publikasi1', 500))), '{}'::jsonb),
    '2', nullif(jsonb_strip_nulls(jsonb_build_object(
           'jalur', private.ta_teks(x ->> 'jalur_publikasi2', 200), 'status', private.ta_teks(x ->> 'status_publikasi2', 100),
           'nama', private.ta_teks(x ->> 'nama_publikasi2', 500), 'judul', private.ta_teks(x ->> 'judul_artikel2', 1000))), '{}'::jsonb)));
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
      pembimbing_teks, pembimbing2_teks, pembimbing_id, pembimbing2_id, link_berkas, link_berkas2, keterangan, sumber, judul_artikel, jalur_mahasiswa, publikasi_form)
  values (p_jenis, p_tahap, v_waktu, v_nim, private.nim_baku(v_nim),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'nama', ''), '\s+', ' ', 'g')), 200), ''),
      nullif(lower(left(btrim(coalesce(x ->> 'email', '')), 200)), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul', ''), '\s+', ' ', 'g')), 1000), ''),
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul_en', ''), '\s+', ' ', 'g')), 1000), ''),
      v_pb, v_pb2, private.dosen_dari_teks(v_pb), private.dosen_dari_teks(v_pb2), v_link, v_link2,
      nullif(left(btrim(coalesce(x ->> 'keterangan', '')), 2000), ''), p_sumber,
      nullif(left(btrim(regexp_replace(coalesce(x ->> 'judul_artikel', ''), '\s+', ' ', 'g')), 1000), ''),
      private.ta_teks(x ->> 'jalur_mahasiswa', 100), nullif(v_pub, '{}'::jsonb))
  on conflict (jenis, tahap, kunci_nim, waktu) do nothing
  returning id into v_id;
  return jsonb_build_object('status', case when v_id is null then 'ganda' else 'baru' end, 'id', v_id);
end $$;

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
       coalesce(p.tugas_akhir_id, t.id) as tugas_akhir_id,
       p.judul_artikel,
       (select pu.judul from sipintas.publikasi pu where pu.tugas_akhir_id = t.id and pu.ke = 1) as ta_judul_artikel,
       p.jalur_mahasiswa, p.publikasi_form, t.program as ta_program, t.jumlah_naskah as ta_jumlah_naskah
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

create or replace function sipintas.ta_proses_pendaftaran(p_ids uuid[], p_ubah jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r record; c jsonb; v_hasil jsonb := '[]';
  v_nim text; v_nama text; v_email text; v_judul text; v_pb uuid; v_pb2 uuid;
  v_mhs uuid; v_ta record; v_ta_id uuid; v_aksi text; v_pesan text; v_warn text[];
  v_jenjang text; v_last record; v_tpb uuid; v_email_ada uuid;
  v_tx sipintas.tugas_akhir%rowtype; v_prog text; v_n smallint; v_p jsonb; v_jp text; v_j1 text; v_j2 text; v_ke smallint;
  v_judul_pub text; v_st text;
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

      else  -- tahap akhir: memperbarui tugas akhir yang sama (proposal → seminar akhir)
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
          if not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = v_ta_id and u.tahap = 'proposal' and u.status = 'selesai') then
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
                          else format('%s → seminar %s; judul%s diperbarui',
                                      initcap(replace(v_ta.status, '_', ' ')), case r.jenis when 'tesis' then 'tesis' else 'akhir' end,
                                      case when r.link_berkas is not null then ' & naskah' else '' end) end;
        else
          v_ta_id := v_ta.id; v_aksi := 'sudah';
          v_pesan := format('Sudah tercatat (status %s) — tidak diubah', v_ta.status);
        end if;
      end if;

      -- tesis: jalur mahasiswa (Reguler/MBR), jumlah naskah publikasi, dan data publikasi 1 & 2 dari form
      --   MBR: 1 jurnal internasional bereputasi ATAU 2 prosiding konferensi internasional bereputasi
      --   (jalur publikasi 1 = konferensi -> 2 naskah; jurnal -> 1 naskah). Reguler: 1 naskah.
      if r.jenis = 'tesis' and v_aksi in ('dibuat','diperbarui') then
        select t.* into v_tx from sipintas.tugas_akhir t where t.id = v_ta_id;
        v_prog := coalesce(nullif(c ->> 'program', ''), private.tesis_program_form(r.jalur_mahasiswa), v_tx.program);
        v_j1 := private.tesis_jenis_publikasi_form(r.publikasi_form -> '1' ->> 'jalur');
        v_j2 := private.tesis_jenis_publikasi_form(r.publikasi_form -> '2' ->> 'jalur');
        v_n := case when v_prog <> 'mbr' then 1
                    when nullif(c ->> 'jumlah_naskah', '') is not null then (c ->> 'jumlah_naskah')::smallint
                    when v_j1 like 'konferensi%' then 2
                    when v_j1 like 'jurnal%' then 1
                    when v_j2 is not null then 2
                    when v_tx.program = 'mbr' then v_tx.jumlah_naskah
                    else 1 end;
        if (v_prog, v_n) is distinct from (v_tx.program, v_tx.jumlah_naskah) then
          update sipintas.tugas_akhir set program = v_prog, jumlah_naskah = v_n where id = v_ta_id;
          v_warn := v_warn || case when v_prog = 'mbr' and v_n = 2 then text 'program MBR, 2 naskah publikasi (konferensi)'
                                   when v_prog = 'mbr' and v_j1 is null then text 'program MBR (jalur publikasi belum diisi: sementara 1 naskah)'
                                   when v_prog = 'mbr' then text 'program MBR, 1 naskah publikasi (jurnal)'
                                   else text 'program Reguler' end;
        end if;
        if v_prog = 'mbr' then
          if v_j1 like 'jurnal%' and v_j1 <> 'jurnal_internasional' then
            v_warn := v_warn || text 'periksa: MBR jalur jurnal mensyaratkan jurnal internasional bereputasi';
          end if;
          if v_n = 2 and 'konferensi_nasional' in (v_j1, v_j2) then
            v_warn := v_warn || text 'periksa: MBR jalur prosiding mensyaratkan konferensi internasional bereputasi';
          end if;
          if v_n = 2 and r.tahap = 'akhir' and r.publikasi_form -> '2' is null then
            v_warn := v_warn || text 'data publikasi 2 belum diisi';
          end if;
        elsif r.publikasi_form -> '2' is not null then
          v_warn := v_warn || text 'Reguler: data publikasi 2 di form diabaikan';
        end if;
        -- data publikasi per naskah (selama ujian naskah itu belum dikunci/selesai); isian kosong tidak menghapus data lama
        for v_ke in 1 .. v_n loop
          v_p := coalesce(r.publikasi_form -> v_ke::text, '{}'::jsonb);
          v_jp := case v_ke when 1 then v_j1 else v_j2 end;
          v_st := private.tesis_status_publikasi_form(v_p ->> 'status');
          v_judul_pub := case v_ke when 1 then nullif(btrim(coalesce(c ->> 'judul_artikel', r.judul_artikel, '')), '')
                                   else nullif(btrim(coalesce(c ->> 'judul_artikel2', v_p ->> 'judul', '')), '') end;
          if coalesce(v_judul_pub, v_jp, v_st, v_p ->> 'nama') is not null
             and not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = v_ta_id and u.tahap = 'publikasi'
                             and u.ke = v_ke and (u.dikunci or u.status = 'selesai')) then
            insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue)
            values (v_ta_id, v_ke, v_judul_pub, v_jp, v_st, v_p ->> 'nama')
            on conflict (tugas_akhir_id, ke) do update
              set judul = coalesce(excluded.judul, sipintas.publikasi.judul),
                  jenis_publikasi = coalesce(excluded.jenis_publikasi, sipintas.publikasi.jenis_publikasi),
                  status_publikasi = coalesce(excluded.status_publikasi, sipintas.publikasi.status_publikasi),
                  nama_venue = coalesce(excluded.nama_venue, sipintas.publikasi.nama_venue);
            v_warn := v_warn || format('data publikasi %s dicatat', v_ke);
          end if;
        end loop;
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


revoke execute on function private.ta_teks(text, int), private.tesis_program_form(text), private.tesis_jenis_publikasi_form(text),
  private.tesis_status_publikasi_form(text), private.ta_simpan_pendaftaran(text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) from public, anon;
grant execute on function sipintas.ta_proses_pendaftaran(uuid[], jsonb) to authenticated;
grant select on sipintas.v_pendaftaran, sipintas.v_rekap, sipintas.v_ta, sipintas.v_kartu_ujian to authenticated;
